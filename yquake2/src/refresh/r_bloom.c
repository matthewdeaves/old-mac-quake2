/*
 * Copyright (C) 1997-2001 Id Software, Inc.
 * Copyright (C) 2006      Quake2Evolved / KMQuake2 (bloom concept)
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or (at
 * your option) any later version.
 *
 * This program is distributed in the hope that it will be useful, but
 * WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
 *
 * See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA
 * 02111-1307, USA.
 *
 * =======================================================================
 *
 * Light bloom — a fixed-function fullscreen post-process re-expressed for
 * the yquake2 5.11 GL1 path from the classic Quake2Evolved/KMQuake2 effect
 * (r_bloom.c). NO ARB_fragment_program / FBO needed: it captures the back
 * buffer with glCopyTexSubImage2D, downsamples into a small effect texture,
 * darkens to isolate the bright areas, applies a cheap separable blur via
 * additive offset passes, and composites the result additively back over
 * the 3D view. Runs at the end of R_RenderView, before the 2D HUD.
 *
 * Fillrate-heavy (several small fullscreen passes), so it is gated per
 * machine via gl_bloom and meant for boxes with GPU headroom (g4-radeon9000
 * under its vsync cap, the iMac, and the Intel/Core2 path).
 *
 * =======================================================================
 */

#include "header/local.h"

cvar_t *gl_bloom;            /* master on/off */
cvar_t *gl_bloom_alpha;      /* composite intensity */
cvar_t *gl_bloom_darken;     /* bright-pass strength (multiply passes) */
cvar_t *gl_bloom_size;       /* effect-texture size (pow2, 64..512) */
cvar_t *gl_bloom_fastrestore; /* restore only the workspace for a full-screen view */

/* TEXNUM_BLOOMSCREEN (pow2 >= view, raw back-buffer copy) and
 * TEXNUM_BLOOMEFFECT (BLOOM_SIZE^2, downsampled + blurred) are fixed manual
 * texnums, not image_t — see header/local.h. Created straight via
 * qglTexImage2D below, at their real requested size: R_LoadPic/R_Upload32
 * caps any upload at 256x256, which silently truncated the screen-res
 * capture texture while this file kept using the uncapped dimensions for
 * glCopyTexSubImage2D, so the capture wrote past the real texture and the
 * driver dropped it — bloom read back as a black box. See MISTAKES.md. */

static int screen_tex_w, screen_tex_h; /* pow2 dims of the screen texture */
static int BLOOM_SIZE;                  /* effect-texture edge (pow2) */

/* View rectangle currently being processed (from r_newrefdef). */
static int   v_x, v_y, v_w, v_h;
/* The capture always spans the whole window, so a reduced view's border
 * (where the bottom-left workspace then lands) can be restored too (#80).
 * scr_tcw/scr_tch: the window's extent in the pow2 screen texture;
 * view_s0..view_t1: the view rectangle's sub-range within it. */
static float scr_tcw, scr_tch;
static float view_s0, view_t0, view_s1, view_t1;

static qboolean bloom_inited = false;
static qboolean bloom_diagnostics_pending = true;
static qboolean bloom_scene_resolved;

static int
R_Bloom_RoundUpPow2(int v)
{
	int p = 1;
	while (p < v)
	{
		p *= 2;
	}
	return p;
}

void
R_InitBloomTextures(void)
{
	bloom_inited = false;
	bloom_diagnostics_pending = true;

	if (!gl_bloom->value)
	{
		return;
	}

	/* effect texture size — clamp to a sane pow2 in [64,512] */
	BLOOM_SIZE = (int)gl_bloom_size->value;
	if (BLOOM_SIZE < 64)
	{
		BLOOM_SIZE = 64;
	}
	BLOOM_SIZE = R_Bloom_RoundUpPow2(BLOOM_SIZE);
	if (BLOOM_SIZE > 512)
	{
		BLOOM_SIZE = 512;
	}

	/* screen texture must be pow2 and at least the window size */
	screen_tex_w = R_Bloom_RoundUpPow2(vid.width);
	screen_tex_h = R_Bloom_RoundUpPow2(vid.height);

	/* don't let the effect texture exceed the screen texture */
	while (BLOOM_SIZE > screen_tex_w || BLOOM_SIZE > screen_tex_h)
	{
		BLOOM_SIZE /= 2;
	}
	if (BLOOM_SIZE < 32)
	{
		return; /* window too small — leave disabled */
	}

	/* Dedicated render targets at their EXACT size — see the comment at the
	 * top of this file for why not R_LoadPic. NULL data: both are written
	 * by glCopyTexSubImage2D before ever being read (R_Bloom() captures
	 * into TEXNUM_BLOOMSCREEN first thing, and downsamples that into
	 * TEXNUM_BLOOMEFFECT immediately after), so uninitialised storage is
	 * never sampled. Re-entrant: a later vid_restart / resolution change
	 * just re-specifies the same two fixed texnums via glTexImage2D, which
	 * discards and reallocates GL's storage — no separate free step. */
	R_Bind(TEXNUM_BLOOMSCREEN);
	qglTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, screen_tex_w, screen_tex_h, 0,
			GL_RGBA, GL_UNSIGNED_BYTE, NULL);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP);

	R_Bind(TEXNUM_BLOOMEFFECT);
	qglTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, BLOOM_SIZE, BLOOM_SIZE, 0,
			GL_RGBA, GL_UNSIGNED_BYTE, NULL);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP);
	qglTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP);

	bloom_inited = true;
}

/* Draw a textured quad in the current ortho workspace, sampling texcoords
 * s0..s1 x t0..t1 (t1 at the top edge); the quad spans (x,y)..(x+w,y+h). */
static void
R_Bloom_QuadST(float x, float y, float w, float h,
		float s0, float t0, float s1, float t1)
{
	qglBegin(GL_QUADS);
	qglTexCoord2f(s0, t1); qglVertex2f(x, y);
	qglTexCoord2f(s0, t0); qglVertex2f(x, y + h);
	qglTexCoord2f(s1, t0); qglVertex2f(x + w, y + h);
	qglTexCoord2f(s1, t1); qglVertex2f(x + w, y);
	qglEnd();
}

/* As above from texcoord (0,0); tcw/tch are the extents (top-right). */
static void
R_Bloom_Quad(float x, float y, float w, float h, float tcw, float tch)
{
	R_Bloom_QuadST(x, y, w, h, 0, 0, tcw, tch);
}

/* Take this frame's view rectangle from r_newrefdef, in GL window
 * coordinates, and its texcoords within the whole-window capture. */
static void
R_Bloom_SetView(void)
{
	v_x = r_newrefdef.x;
	v_y = vid.height - r_newrefdef.height - r_newrefdef.y; /* GL origin = bottom-left */
	v_w = r_newrefdef.width;
	v_h = r_newrefdef.height;

	scr_tcw = (float)vid.width / (float)screen_tex_w;
	scr_tch = (float)vid.height / (float)screen_tex_h;
	view_s0 = (float)v_x / (float)screen_tex_w;
	view_t0 = (float)v_y / (float)screen_tex_h;
	view_s1 = (float)(v_x + v_w) / (float)screen_tex_w;
	view_t1 = (float)(v_y + v_h) / (float)screen_tex_h;
}

/* Restore the scene pixels overwritten by the bloom workspace. */
static void
R_Bloom_RestoreScene(void)
{
	if (!bloom_scene_resolved && gl_bloom_fastrestore->value)
	{
		/* Only the bottom-left workspace was overwritten, and the capture
		 * spans the whole window, so this holds for reduced views too.
		 * Preserve 1:1 texel mapping. */
		R_Bloom_Quad(0, vid.height - BLOOM_SIZE, BLOOM_SIZE, BLOOM_SIZE,
			(float)BLOOM_SIZE / screen_tex_w, (float)BLOOM_SIZE / screen_tex_h);
	}
	else
	{
		/* Whole window: a reduced view's border gets its workspace corner
		 * back as well as the view itself (#80). */
		R_Bloom_Quad(0, 0, vid.width, vid.height, scr_tcw, scr_tch);
	}
}

/* Single offset additive sample of the effect texture onto itself. */
static void
R_Bloom_SamplePass(int xofs, int yofs, float intensity)
{
	qglColor4f(intensity, intensity, intensity, 1.0f);
	R_Bloom_Quad(xofs, yofs, BLOOM_SIZE, BLOOM_SIZE, 1.0f, 1.0f);
}

void
R_Bloom(void)
{
	int i;
	float blur;
	qboolean diagnose;
	GLint read_buffer = 0;
	GLint draw_buffer = 0;
	GLenum capture_error = GL_NO_ERROR;
	GLenum downsample_error = GL_NO_ERROR;
	GLenum darken_error = GL_NO_ERROR;
	GLenum blur_x_error = GL_NO_ERROR;
	GLenum blur_y_error = GL_NO_ERROR;
	GLenum composite_error = GL_NO_ERROR;

	if (!gl_bloom->value || (r_newrefdef.rdflags & RDF_NOWORLDMODEL))
	{
		return;
	}

	if (!bloom_inited)
	{
		R_InitBloomTextures();
		if (!bloom_inited)
		{
			return;
		}
	}

	diagnose = bloom_diagnostics_pending;

	/* drain any pending batch before we take over GL state */
	R_ApplyGLBuffer();

	R_Bloom_SetView();

	/* Record the context's framebuffer state once. Supported renderers pay no
	 * per-frame glGetError cost after this diagnostic frame. */
	if (diagnose)
	{
		while (qglGetError() != GL_NO_ERROR)
		{
		}
		qglGetIntegerv(GL_READ_BUFFER, &read_buffer);
		qglGetIntegerv(GL_DRAW_BUFFER, &draw_buffer);
	}

	/* --- common 2D state for the post pass --- */
	qglDisable(GL_DEPTH_TEST);
	qglDepthMask(GL_FALSE);
	qglDisable(GL_CULL_FACE);
	qglDisable(GL_ALPHA_TEST);
	qglDisable(GL_FOG);
	if (qglSelectTextureSGIS || qglActiveTextureARB)
	{
		R_EnableMultitexture(false); /* single TMU0 for all bloom passes */
	}
	qglMatrixMode(GL_PROJECTION);
	qglPushMatrix();
	qglMatrixMode(GL_MODELVIEW);
	qglPushMatrix();
	qglLoadIdentity();

	/* 1. capture the whole window into the screen texture (1:1). For the
	 *    normal full view that is exactly the view; a reduced view also
	 *    brings its border, which the workspace below overwrites (#80). */
	R_Bind(TEXNUM_BLOOMSCREEN);
	bloom_scene_resolved = R_SceneResolveBloom();
	if (!bloom_scene_resolved)
	{
		R_ScenePresent();
		qglCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, vid.width, vid.height);
	}
	if (diagnose)
	{
		capture_error = qglGetError();
	}

	/* 2. downsample: render the captured view into the BLOOM_SIZE corner,
	 *    then copy that into the effect texture. */
	qglViewport(0, 0, BLOOM_SIZE, BLOOM_SIZE);
	qglMatrixMode(GL_PROJECTION);
	qglLoadIdentity();
	qglOrtho(0, BLOOM_SIZE, BLOOM_SIZE, 0, -10, 100);
	qglMatrixMode(GL_MODELVIEW);
	qglLoadIdentity();

	R_TexEnv(GL_MODULATE);
	qglDisable(GL_BLEND);
	{
		/* The captured scene already has gl_overbrightbits' GL_RGB_SCALE_EXT
		 * baked into every lightmapped pixel (r_surf.c applies it per-surface
		 * during the main draw, well before bloom ever sees the framebuffer —
		 * there is no discrete "pre-overbright" point in the pipeline to move
		 * this capture to instead). Left uncompensated, the darkening pass
		 * below crushes toward true black assuming a normal 0..1 scene; an
		 * already 2x/4x-boosted scene has ordinary mid-brightness surfaces
		 * pushed close enough to white that they survive the crush alongside
		 * real light sources, so nearly the whole view blooms instead of just
		 * the bright spots — measured as a heavy yellow/orange wash on every
		 * machine tested with overbright on (x86-radeon580x gl_overbrightbits 4,
		 * G5 Quad gl_overbrightbits 2 — same failure shape at both values,
		 * issue #33). Scaling the downsample by 1/overbright here restores
		 * the scene to the un-boosted brightness the rest of this file's
		 * math already assumes, before any of it runs. Division guarded:
		 * value can be 0 (overbright off) or unset this early only in a
		 * theoretical init-order edge case, not normal play. */
		float ob = gl_overbrightbits->value;
		float comp = (ob >= 1.0f) ? (1.0f / ob) : 1.0f;
		qglColor4f(comp, comp, comp, 1);
	}
	R_Bind(TEXNUM_BLOOMSCREEN);
	R_Bloom_QuadST(0, 0, BLOOM_SIZE, BLOOM_SIZE,
			view_s0, view_t0, view_s1, view_t1);

	R_Bind(TEXNUM_BLOOMEFFECT);
	qglCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, BLOOM_SIZE, BLOOM_SIZE);
	if (diagnose)
	{
		downsample_error = qglGetError();
	}

	qglEnable(GL_BLEND);

	/* 3. darkening passes — multiply the small image by itself to crush
	 *    midtones and keep only the bright sources. */
	if (gl_bloom_darken->value)
	{
		qglBlendFunc(GL_DST_COLOR, GL_ZERO);
		R_Bind(TEXNUM_BLOOMEFFECT);
		for (i = 0; i < (int)gl_bloom_darken->value; i++)
		{
			qglColor4f(1, 1, 1, 1);
			R_Bloom_Quad(0, 0, BLOOM_SIZE, BLOOM_SIZE, 1.0f, 1.0f);
		}
		qglCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, BLOOM_SIZE, BLOOM_SIZE);
		if (diagnose)
		{
			darken_error = qglGetError();
		}
	}

	/* 4. separable-ish blur: additive offset taps in X then Y, re-copying
	 *    the accumulator between axes. */
	blur = 1.0f;
	qglBlendFunc(GL_ONE, GL_ONE);
	R_Bind(TEXNUM_BLOOMEFFECT);

	qglColor4f(0.5f, 0.5f, 0.5f, 1.0f); /* base re-add */
	R_Bloom_Quad(0, 0, BLOOM_SIZE, BLOOM_SIZE, 1.0f, 1.0f);
	for (i = 1; i <= 4; i++)
	{
		float w = blur * (1.0f - (i / 5.0f)) * 0.3f;
		R_Bloom_SamplePass(i, 0, w);
		R_Bloom_SamplePass(-i, 0, w);
	}
	qglCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, BLOOM_SIZE, BLOOM_SIZE);
	if (diagnose)
	{
		blur_x_error = qglGetError();
	}

	R_Bind(TEXNUM_BLOOMEFFECT);
	qglColor4f(0.5f, 0.5f, 0.5f, 1.0f);
	R_Bloom_Quad(0, 0, BLOOM_SIZE, BLOOM_SIZE, 1.0f, 1.0f);
	for (i = 1; i <= 4; i++)
	{
		float w = blur * (1.0f - (i / 5.0f)) * 0.3f;
		R_Bloom_SamplePass(0, i, w);
		R_Bloom_SamplePass(0, -i, w);
	}
	qglCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, BLOOM_SIZE, BLOOM_SIZE);
	if (diagnose)
	{
		blur_y_error = qglGetError();
	}

	/* 5. composite over the full view rectangle.
	 *
	 * The downsample/darken/blur passes above rendered into the bottom-left
	 * corner of the BACK BUFFER (the sample workspace), corrupting it. So
	 * first blit the captured original scene back over the whole view in
	 * REPLACE mode — this restores everything including that corner — then
	 * add the bloom on top. */
	qglViewport(0, 0, vid.width, vid.height);
	qglMatrixMode(GL_PROJECTION);
	qglLoadIdentity();
	qglOrtho(0, vid.width, vid.height, 0, -10, 100);
	qglMatrixMode(GL_MODELVIEW);
	qglLoadIdentity();

	/* 5a. restore the scene from the captured screen texture */
	qglDisable(GL_BLEND);
	R_TexEnv(GL_REPLACE);
	qglColor4f(1, 1, 1, 1);
	R_Bind(TEXNUM_BLOOMSCREEN);
	R_Bloom_RestoreScene();

	/* 5b. add the bloom */
	qglEnable(GL_BLEND);
	R_TexEnv(GL_MODULATE);
	qglBlendFunc(GL_ONE, GL_ONE);
	R_Bind(TEXNUM_BLOOMEFFECT);
	{
		float a = gl_bloom_alpha->value;
		qglColor4f(a, a, a, 1.0f);
		R_Bloom_Quad(r_newrefdef.x, r_newrefdef.y,
				r_newrefdef.width, r_newrefdef.height, 1.0f, 1.0f);
	}

	if (diagnose)
	{
		composite_error = qglGetError();
		ri.Con_Printf(PRINT_ALL,
			"Bloom GL diagnostics: read 0x%x, draw 0x%x, "
			"capture 0x%x, downsample 0x%x, darken 0x%x, "
			"blur-x 0x%x, blur-y 0x%x, composite 0x%x.\n",
			read_buffer, draw_buffer, capture_error, downsample_error,
			darken_error, blur_x_error, blur_y_error, composite_error);
		bloom_diagnostics_pending = false;
	}

	/* 6. restore state. The caller runs R_SetGL2D next (HUD) and
	 *    R_SetupGL next frame, but leave things tidy regardless. */
	qglColor4f(1, 1, 1, 1);
	qglBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
	qglDisable(GL_BLEND);
	qglMatrixMode(GL_PROJECTION);
	qglPopMatrix();
	qglMatrixMode(GL_MODELVIEW);
	qglPopMatrix();
	qglViewport(0, 0, vid.width, vid.height);
	qglDepthMask(GL_TRUE);
	qglEnable(GL_DEPTH_TEST);
}

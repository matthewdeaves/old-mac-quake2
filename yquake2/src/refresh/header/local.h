/*
 * Copyright (C) 1997-2001 Id Software, Inc.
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
 * Local header for the refresher.
 *
 * =======================================================================
 */

#ifndef REF_LOCAL_H
#define REF_LOCAL_H

#include <stdio.h>
#include <ctype.h>
#include <math.h>

#if defined(__APPLE__)
#include <OpenGL/gl.h>
#else
#include <GL/gl.h>
#endif

#include "../../client/header/ref.h"
#include "../../backends/generic/header/qgl.h"

#ifndef GL_COLOR_INDEX8_EXT
 #define GL_COLOR_INDEX8_EXT GL_COLOR_INDEX
#endif

#ifndef GL_EXT_texture_filter_anisotropic
 #define GL_TEXTURE_MAX_ANISOTROPY_EXT 0x84FE
 #define GL_MAX_TEXTURE_MAX_ANISOTROPY_EXT 0x84FF
#endif

#ifndef GL_ARB_multitexture
 #define GL_TEXTURE0_ARB 0x84C0
 #define GL_TEXTURE1_ARB 0x84C1
#endif

#ifndef GL_VERSION_1_3
 #define GL_TEXTURE1 0x84C1
#endif

/* MSAA enum — defined since GL 1.3 / GL_ARB_multisample (1999). The
 * Panther 10.3.9 OpenGL.framework predates it on the symbol level even
 * though the runtime supports the call. Define manually to keep the
 * build clean on the oldest SDK. */
#ifndef GL_MULTISAMPLE
 #define GL_MULTISAMPLE 0x809D
#endif
#ifndef GL_SAMPLE_BUFFERS
 #define GL_SAMPLE_BUFFERS 0x80A8
#endif
#ifndef GL_SAMPLES
 #define GL_SAMPLES 0x80A9
#endif

/* GL_ARB_point_sprite — point-sprite mode + automatic texcoord
 * generation on point primitives. ARB extension from 2003 (GL 2.0
 * core), present on Radeon 9000+ / GMA 950+. */
#ifndef GL_POINT_SPRITE_ARB
 #define GL_POINT_SPRITE_ARB 0x8861
#endif
#ifndef GL_COORD_REPLACE_ARB
 #define GL_COORD_REPLACE_ARB 0x8862
#endif

#define TEXNUM_LIGHTMAPS 1024
#define TEXNUM_SCRAPS 1152
#define TEXNUM_IMAGES 1153
#define MAX_GLTEXTURES 1024
/* yquake2-ppc — bloom's two render targets. Fixed manual texnums, one past
 * the TEXNUM_IMAGES range (1153..1153+MAX_GLTEXTURES-1 = 2176), created
 * straight via qglTexImage2D (r_bloom.c) rather than through R_LoadPic /
 * gltextures[], which caps any upload at 256x256 and does not fit a
 * screen-resolution render target. See MISTAKES.md. */
#define TEXNUM_BLOOMSCREEN 2177
#define TEXNUM_BLOOMEFFECT 2178
#define MAX_SCRAPS 1
#define BLOCK_WIDTH 128
#define BLOCK_HEIGHT 128
#define REF_VERSION "Yamagi Quake II OpenGL Refresher"
#define MAX_LBM_HEIGHT 480
#define BACKFACE_EPSILON 0.01
#define DYNAMIC_LIGHT_WIDTH 128
#define DYNAMIC_LIGHT_HEIGHT 128
#define LIGHTMAP_BYTES 4
#define MAX_LIGHTMAPS 128
#define GL_LIGHTMAP_FORMAT GL_RGBA

/* Group-draw buffer (Phase B #3 — ported from yquake2-latest):
 * accumulate many surfaces' vertex data into one big array, fire one
 * glDrawElements per batch. Massive submission-overhead reduction on
 * 1999-era drivers (R128, GF2 MX). MAX_VERTICES at 16384 matches latest;
 * total buffer footprint is ~832KB which is fine for any of our targets.
 * MAX_TEXTURE_UNITS=2 covers the multitex (color + lightmap) case;
 * higher slot count would need different combine logic anyway. */
#define MAX_VERTICES        16384
#define MAX_INDICES         (MAX_VERTICES * 4)
#define MAX_TEXTURE_UNITS   2

typedef enum
{
	buf_2d,
	buf_singletex,
	buf_mtex,
	buf_alpha,
	buf_alias,
	buf_flash,
	buf_shadow
} buffered_draw_t;

typedef struct
{
	buffered_draw_t type;

	GLfloat  vtx[MAX_VERTICES * 3];                  /* xyz */
	GLfloat  tex[MAX_TEXTURE_UNITS][MAX_VERTICES * 2]; /* per-TMU st */
	GLubyte  clr[MAX_VERTICES * 4];                  /* rgba */
	GLushort idx[MAX_INDICES];                       /* draw indices */

	GLuint   vt, tx, cl;     /* write cursors into vtx/tex/clr (GLfloat / GLubyte counts) */

	int      texture[MAX_TEXTURE_UNITS];
	int      flags;          /* entity / surface flags relevant to this batch */
	float    alpha;
} glbuffer_t;

extern glbuffer_t gl_buf;

void R_ResetGLBuffer(void);
void R_ApplyGLBuffer(void);
void R_UpdateGLBuffer(buffered_draw_t type, int colortex, int lighttex,
		int flags, float alpha);
void R_SetBufferIndices(GLenum primitive, GLuint vertices_num);

/* Append-one-vertex macros. Caller must precede a sequence of N of these
 * with one R_SetBufferIndices(prim, N) call so triangulation indices land
 * correctly. */
#define GLBUFFER_VERTEX(X, Y, Z) \
	gl_buf.vtx[gl_buf.vt] = (X); gl_buf.vtx[gl_buf.vt+1] = (Y); \
	gl_buf.vtx[gl_buf.vt+2] = (Z); gl_buf.vt += 3;

#define GLBUFFER_SINGLETEX(S, T) \
	gl_buf.tex[0][gl_buf.tx] = (S); gl_buf.tex[0][gl_buf.tx+1] = (T); \
	gl_buf.tx += 2;

#define GLBUFFER_MULTITEX(CS, CT, LS, LT) \
	gl_buf.tex[0][gl_buf.tx] = (CS); gl_buf.tex[0][gl_buf.tx+1] = (CT); \
	gl_buf.tex[1][gl_buf.tx] = (LS); gl_buf.tex[1][gl_buf.tx+1] = (LT); \
	gl_buf.tx += 2;

#define GLBUFFER_COLOR(R, G, B, A) \
	gl_buf.clr[gl_buf.cl] = (R); gl_buf.clr[gl_buf.cl+1] = (G); \
	gl_buf.clr[gl_buf.cl+2] = (B); gl_buf.clr[gl_buf.cl+3] = (A); \
	gl_buf.cl += 4;

/* up / down */
#define PITCH 0

/* left / right */
#define YAW 1

/* fall over */
#define ROLL 2

#ifndef __VIDDEF_T
 #define __VIDDEF_T

typedef struct
{
	int width, height; /* coordinates from main game */
} viddef_t;

#endif

extern viddef_t vid;

/*
 * skins will be outline flood filled and mip mapped
 * pics and sprites with alpha will be outline flood filled
 * pic won't be mip mapped
 *
 * model skin
 * sprite frame
 * wall texture
 * pic
 */
typedef enum
{
	it_skin,
	it_sprite,
	it_wall,
	it_pic,
	it_sky
} imagetype_t;

typedef struct image_s
{
	char name[MAX_QPATH];               /* game path, including extension */
	imagetype_t type;
	int width, height;                  /* source image */
	int upload_width, upload_height;    /* after power of two and picmip */
	int registration_sequence;          /* 0 = free */
	struct msurface_s *texturechain;    /* for sort-by-texture world drawing */
	int texnum;                         /* gl texture binding */
	float sl, tl, sh, th;               /* 0,0 - 1,1 unless part of the scrap */
	qboolean scrap;
	qboolean has_alpha;

	/* CONTENTS_* from the .wal header, 0 for anything not loaded from a wal.
	 * Only the liquid bits are used, to tell lava and slime from water when
	 * drawing the gl_caustics overlay. See R_EmitWaterPolys. */
	int contents;

	qboolean paletted;
} image_t;

typedef enum
{
	rserr_ok,

	rserr_invalid_fullscreen,
	rserr_invalid_mode,

	rserr_unknown
} rserr_t;

#include "model.h"

void GL_BeginRendering(int *x, int *y, int *width, int *height);
void GL_EndRendering(void);

void R_SetDefaultState(void);

extern float gldepthmin, gldepthmax;

typedef struct
{
	float x, y, z;
	float s, t;
	float r, g, b;
} glvert_t;

extern image_t gltextures[MAX_GLTEXTURES];
extern int numgltextures;

extern image_t *r_notexture;
extern image_t *r_particletexture;
extern image_t *r_shelltexture;   /* yquake2-ppc — sphere-map glow for RF_SHELL (gl_glows) */
extern image_t *r_caustictexture; /* yquake2-ppc — animated caustic overlay for water surfaces (gl_caustics) */
/* yquake2-ppc — bloom's render targets are NOT image_t: TEXNUM_BLOOMSCREEN /
 * TEXNUM_BLOOMEFFECT above are fixed manual texnums created straight via
 * qglTexImage2D, so there is no registration_sequence lifetime to protect
 * and no gltextures[] slot to leak. */
extern entity_t *currententity;
extern model_t *currentmodel;
extern int r_visframecount;
extern int r_framecount;
extern cplane_t frustum[4];
extern int c_brush_polys, c_alias_polys;
extern int gl_filter_min, gl_filter_max;

/* view origin */
extern vec3_t vup;
extern vec3_t vpn;
extern vec3_t vright;
extern vec3_t r_origin;

/* screen size info */
extern refdef_t r_newrefdef;
extern int r_viewcluster, r_viewcluster2, r_oldviewcluster, r_oldviewcluster2;

extern cvar_t *gl_norefresh;
extern cvar_t *gl_lefthand;
extern cvar_t *gl_farsee;
extern cvar_t *gl_drawentities;
extern cvar_t *gl_drawworld;
extern cvar_t *gl_speeds;
extern cvar_t *gl_fullbright;
extern cvar_t *gl_novis;
extern cvar_t *gl_nocull;
extern cvar_t *gl_lerpmodels;
extern cvar_t *gl_glows;   /* yquake2-ppc — sphere-map energy glow on RF_SHELL alias models */
extern cvar_t *gl_trans_lighting;   /* yquake2-ppc — lightmap-modulate translucent surfaces (glass/grates). Map-load latched. */
extern cvar_t *gl_caustics;   /* yquake2-ppc — animated additive caustic overlay on water surfaces */
extern cvar_t *gl_bloom;        /* yquake2-ppc — fixed-function light bloom post-process */
extern cvar_t *gl_bloom_alpha;
extern cvar_t *gl_bloom_darken;
extern cvar_t *gl_bloom_size;
extern cvar_t *gl_bloom_fastrestore;

extern cvar_t *gl_lightlevel;
extern cvar_t *gl_overbrightbits;

/* yquake2-ppc Phase B #1 — subrect upload toggle for dynamic lightmaps */
extern cvar_t *gl_lightmap_subrect;

/* yquake2-ppc Phase C #2 — gl_waterwarp underwater frustum warp */
extern cvar_t *gl_waterwarp;

/* yquake2-ppc — MSAA sample count (CVAR_LATCH: requires vid_restart) */
extern cvar_t *gl_msaa_samples;
extern cvar_t *gl_scene_resolve;
qboolean R_SceneInit(void);
void R_SceneShutdown(void);
void R_SceneBegin(void);
qboolean R_SceneResolveBloom(void);
void R_ScenePresent(void);

/* yquake2-ppc — Textured point sprite particles (GL_ARB_point_sprite).
 * Probed at GL init; cvar is the user-visible toggle. */
extern cvar_t   *gl_pointsprites;
extern qboolean  gl_have_pointsprite;

/* yquake2-ppc Phase B #3 — gl_groupdraw group-draw batching toggle */
extern cvar_t *gl_groupdraw;
extern cvar_t *gl_staticworld, *gl_indexedmodels, *gl_lightmap_cache;
extern cvar_t *gl_worldsort;
extern cvar_t *gl_mesh_lockarrays;
void R_BuildWorldMesh(model_t *mod);
void R_FreeWorldMesh(model_t *mod);
void R_FlushWorldMesh(void);
qboolean R_QueueWorldSurface(msurface_t *surf, int texture, int lightmap,
		qboolean multitexture, float scroll);
void R_BuildAliasMesh(model_t *mod);
void R_FreeAliasMesh(model_t *mod);
qboolean R_DrawIndexedAlias(model_t *mod, float (*positions)[4],
		dtrivertx_t *verts, float *shadedots, float *light, float alpha,
		qboolean shell, qboolean glow);
qboolean R_DrawIndexedShadow(model_t *mod, float (*positions)[4],
		float *shade, float lheight, float height);
void R_ClearLightCache(void);
void R_FreeSurfaceQueue(void);

/* yquake2-ppc Tier 2 — gl_minlight clamp + gl_skydistance box size */
extern cvar_t *gl_minlight;
extern cvar_t *gl_skydistance;
extern cvar_t *gl_particle_square;
extern cvar_t *r_2D_unfiltered;

/* cvar-driven GL_FOG (yquake2-ppc Phase C — see src/refresh/r_fog.c) */
extern cvar_t *gl_fog;
extern cvar_t *gl_fog_mode;
extern cvar_t *gl_fog_density;
extern cvar_t *gl_fog_start;
extern cvar_t *gl_fog_end;
extern cvar_t *gl_fog_red;
extern cvar_t *gl_fog_green;
extern cvar_t *gl_fog_blue;
void R_SetFog(void);
void R_UnsetFog(void);
void R_RegisterFogCvars(void);

extern cvar_t *gl_vertex_arrays;

extern cvar_t *gl_ext_swapinterval;
extern cvar_t *gl_ext_palettedtexture;
extern cvar_t *gl_ext_multitexture;
extern cvar_t *gl_ext_pointparameters;
extern cvar_t *gl_ext_compiled_vertex_array;
extern cvar_t *gl_ext_mtexcombine;

extern cvar_t *gl_particle_min_size;
extern cvar_t *gl_particle_max_size;
extern cvar_t *gl_particle_size;
extern cvar_t *gl_particle_att_a;
extern cvar_t *gl_particle_att_b;
extern cvar_t *gl_particle_att_c;

extern cvar_t *gl_nosubimage;
extern cvar_t *gl_bitdepth;
extern cvar_t *gl_mode;

extern cvar_t *gl_customwidth;
extern cvar_t *gl_customheight;

#ifdef RETEXTURE
extern cvar_t *gl_retexturing;
#endif

extern cvar_t *gl_log;
extern cvar_t *gl_lightmap;
extern cvar_t *gl_shadows;
extern cvar_t *gl_stencilshadow;
extern cvar_t *gl_dynamic;
extern cvar_t *gl_nobind;
extern cvar_t *gl_round_down;
extern cvar_t *gl_picmip;
extern cvar_t *gl_skymip;
extern cvar_t *gl_showtris;
extern cvar_t *gl_finish;
extern cvar_t *gl_ztrick;
extern cvar_t *gl_zfix;
extern cvar_t *gl_clear;
extern cvar_t *gl_cull;
extern cvar_t *gl_poly;
extern cvar_t *gl_texsort;
extern cvar_t *gl_polyblend;
extern cvar_t *gl_flashblend;
extern cvar_t *gl_lightmaptype;
extern cvar_t *gl_modulate;
extern cvar_t *gl_playermip;
extern cvar_t *gl_drawbuffer;
extern cvar_t *gl_3dlabs_broken;
extern cvar_t *gl_driver;
extern cvar_t *gl_swapinterval;
extern cvar_t *gl_anisotropic;
extern cvar_t *gl_anisotropic_avail;
extern cvar_t *gl_texturemode;
extern cvar_t *gl_texturealphamode;
extern cvar_t *gl_texturesolidmode;
extern cvar_t *gl_saturatelighting;
extern cvar_t *gl_lockpvs;

extern cvar_t *vid_fullscreen;
extern cvar_t *vid_gamma;

extern cvar_t *intensity;

extern int gl_lightmap_format;
extern int gl_solid_format;
extern int gl_alpha_format;
extern int gl_tex_solid_format;
extern int gl_tex_alpha_format;

extern int c_visible_lightmaps;
extern int c_visible_textures;

extern float r_world_matrix[16];

void R_TranslatePlayerSkin(int playernum);
void R_Bind(int texnum);
void R_MBind(GLenum target, int texnum);
void R_TexEnv(GLenum value);
void R_EnableMultitexture(qboolean enable);
void R_SelectTexture(GLenum);

void R_LightPoint(vec3_t p, vec3_t color);
void R_PushDlights(void);

extern model_t *r_worldmodel;
extern unsigned d_8to24table[256];
extern int registration_sequence;

void V_AddBlend(float r, float g, float b, float a, float *v_blend);
int R_Init(void *hinstance, void *hWnd);
void R_Shutdown(void);

void R_RenderView(refdef_t *fd);
void R_ScreenShot(void);
void R_DrawAliasModel(entity_t *e);
void R_DrawBrushModel(entity_t *e);
void R_DrawSpriteModel(entity_t *e);
void R_DrawBeam(entity_t *e);
void R_DrawWorld(void);
void R_RenderDlights(void);
void R_DrawAlphaSurfaces(void);
void R_RenderBrushPoly(msurface_t *fa);
void R_InitParticleTexture(void);
void R_InitShellTexture(void);
void R_InitCausticTexture(void);
void R_InitBloomTextures(void);
void R_Bloom(void);
void Draw_InitLocal(void);
void R_SubdivideSurface(msurface_t *fa);
qboolean R_CullBox(vec3_t mins, vec3_t maxs);
void R_RotateForEntity(entity_t *e);
void R_MarkLeaves(void);

glpoly_t *WaterWarpPolyVerts(glpoly_t *p);
void R_EmitWaterPolys(msurface_t *fa);
void R_AddSkySurface(msurface_t *fa);
void R_ClearSkyBox(void);
void R_DrawSkyBox(void);
void R_MarkLights(dlight_t *light, int bit, mnode_t *node);

void COM_StripExtension(char *in, char *out);

void Draw_GetPicSize(int *w, int *h, char *name);
void Draw_Pic(int x, int y, char *name);
void Draw_StretchPic(int x, int y, int w, int h, char *name);
void Draw_Char(int x, int y, int c);
void Draw_TileClear(int x, int y, int w, int h, char *name);
void Draw_Fill(int x, int y, int w, int h, int c);
void Draw_FadeScreen(void);
void Draw_StretchRaw(int x, int y, int w, int h, int cols, int rows, byte *data);

void R_BeginFrame(float camera_separation);
void R_SwapBuffers(int);
void R_SetPalette(const unsigned char *palette);

int Draw_GetPalette(void);

void R_ResampleTexture(unsigned *in, int inwidth, int inheight,
		unsigned *out, int outwidth, int outheight);

struct image_s *R_RegisterSkin(char *name);

void LoadPCX(char *filename, byte **pic, byte **palette,
		int *width, int *height);
image_t *LoadWal(char *name);
void LoadJPG(char *origname, byte **pic, int *width, int *height);
void LoadTGA(char *origname, byte **pic, int *width, int *height);
void GetWalInfo(char *name, int *width, int *height);
void GetPCXInfo(char *filename, int *width, int *height);
image_t *R_LoadPic(char *name, byte *pic, int width, int realwidth,
		int height, int realheight, imagetype_t type, int bits);
image_t *R_FindImage(char *name, imagetype_t type);
void R_TextureMode(char *string);
void R_ImageList_f(void);

void R_SetTexturePalette(unsigned palette[256]);

void R_InitImages(void);
void R_ShutdownImages(void);

void R_FreeUnusedImages(void);

void R_TextureAlphaMode(char *string);
void R_TextureSolidMode(char *string);
int Scrap_AllocBlock(int w, int h, int *x, int *y);

/* GL extension emulation functions */
void R_DrawParticles2(int n,
		const particle_t particles[],
		const unsigned colortable[256]);

/* Decals (r_decal.c) — KMQuake2-style world-decal subsystem. Fragment
 * clipping carves a decal patch out of the BSP geometry at the impact
 * point; FIFO storage replaces oldest when full; renderer draws after
 * R_DrawAlphaSurfaces, before HUD. Cleared on R_BeginRegistration. */
typedef struct {
	int firstPoint;        /* index into the shared point pool */
	int numPoints;         /* count of verts in this fragment */
	mnode_t *node;         /* vis node for culling */
} markFragment_t;

int R_MarkFragments(const vec3_t origin, const vec3_t axis[3],
		float radius, int maxPoints, vec3_t *points,
		int maxFragments, markFragment_t *fragments);

void R_AddDecal(const vec3_t origin, const vec3_t normal,
		float radius, int type);
void R_ClearDecals(void);
void R_LoadDecalTextures(void);
void R_DrawDecals(void);
void R_RegisterDecalCvars(void);
void R_LoadShadowImage(void);

/*
 * GL config stuff
 */

typedef struct
{
	int renderer;
	const char *renderer_string;
	const char *vendor_string;
	const char *version_string;
	const char *extensions_string;

	qboolean allow_cds;
	qboolean mtexcombine;

	qboolean anisotropic;
	float max_anisotropy;
} glconfig_t;

typedef struct
{
	float inverse_intensity;
	qboolean fullscreen;

	int prev_mode;

	unsigned char *d_16to8table;

	int lightmap_textures;

	int currenttextures[2];
	int currenttmu;

	float camera_separation;
	qboolean stereo_enabled;

	qboolean hwgamma;

	unsigned char originalRedGammaTable[256];
	unsigned char originalGreenGammaTable[256];
	unsigned char originalBlueGammaTable[256];
} glstate_t;

typedef struct
{
	int internal_format;
	int current_lightmap_texture;

	msurface_t *lightmap_surfaces[MAX_LIGHTMAPS];

	int allocated[BLOCK_WIDTH];

	/* yquake2-ppc Phase B #1 — subrect upload tracking.
	 * dynamic_xmin/xmax bracket the dirty columns since the most
	 * recent LM_InitBlock; LM_UploadBlock(true) uploads only
	 * [dynamic_xmin, dynamic_xmax) × [0, max-height) instead of
	 * the full BLOCK_WIDTH-wide row. Saves AGP bandwidth on the
	 * gl_dynamic=1 cohort (g4-radeon9000, g4-radeon9200, intel-gma950,
	 * x86-radeon580x). Gated behind cvar gl_lightmap_subrect. */
	int dynamic_xmin;
	int dynamic_xmax;

	/* the lightmap texture data needs to be kept in
	   main memory so texsubimage can update properly */
	byte lightmap_buffer[4 * BLOCK_WIDTH * BLOCK_HEIGHT];
} gllightmapstate_t;

extern glconfig_t gl_config;
extern glstate_t gl_state;
extern refimport_t ri;

void GLimp_BeginFrame(float camera_separation);
void GLimp_EndFrame(void);
int GLimp_Init(void);
void GLimp_Shutdown(void);
int GLimp_SetMode(int *pwidth, int *pheight, int mode, qboolean fullscreen);
void GLimp_AppActivate(qboolean active);
void GLimp_EnableLogging(qboolean enable);
void GLimp_LogNewFrame(void);
int GLimp_RebindReadbackFunctions(void);

#endif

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
 * Misc. common stuff
 *
 * =======================================================================
 */

#include "header/common.h"
#include "header/zone.h"
#include <setjmp.h>
#include <signal.h>

/* Set by the SIGTERM / SIGINT / SIGHUP handlers (unix signalhandler.c)
   and by SDL_QUIT. The unix main loop turns it into a normal Com_Quit
   on the main thread; nothing else is safe to do in a signal handler. */
volatile sig_atomic_t quitnextframe = 0;

#if defined(__APPLE__) && !defined(DEDICATED_ONLY)
/*
 * PPC port: per-machine autoexec cfgs ship inside
 * Quake2.app/Contents/Resources/, located at runtime via CFBundle. The
 * .app is then a drop-in distribution unit — end users install by
 * dropping Quake2.app + their own baseq2/pak*.pak next to each other,
 * and the per-machine visual stack travels inside the bundle.
 *
 * CFBundle (not argv[0]) is the right resource locator: argv[0] can be
 * a relative path or symlink, -basedir overrides CWD, and the bench
 * scripts invoke the binary directly. CFBundleGetMainBundle resolves
 * the .app from the executable's own image path, robust across all
 * three launch modes (Finder double-click, bench ssh+exec, headless).
 */
#include <CoreFoundation/CoreFoundation.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <sys/types.h>

/* backends/sdl_osx/SDLMain.m (#87) */
int Q2_MainRendererInfo(unsigned long *family, unsigned long *vram_mb);

static qboolean
Q2_ExecConfigFromBundle(const char *basename)
{
	CFBundleRef bundle = CFBundleGetMainBundle();
	if (!bundle)
	{
		return false;
	}

	CFStringRef cfname = CFStringCreateWithCString(NULL, basename, kCFStringEncodingUTF8);
	if (!cfname)
	{
		return false;
	}
	CFURLRef url = CFBundleCopyResourceURL(bundle, cfname, CFSTR("cfg"), NULL);
	CFRelease(cfname);
	if (!url)
	{
		return false;
	}

	char path[1024];
	Boolean ok = CFURLGetFileSystemRepresentation(url, true, (UInt8 *)path, sizeof(path));
	CFRelease(url);
	if (!ok)
	{
		return false;
	}

	FILE *fp = fopen(path, "rb");
	if (!fp)
	{
		return false;
	}

	fseek(fp, 0, SEEK_END);
	long len = ftell(fp);
	fseek(fp, 0, SEEK_SET);
	if (len <= 0 || len > 65536)
	{
		fclose(fp);
		return false;
	}

	char *buf = (char *)malloc((size_t)len + 2);
	if (!buf)
	{
		fclose(fp);
		return false;
	}
	size_t got = fread(buf, 1, (size_t)len, fp);
	fclose(fp);
	if (got != (size_t)len)
	{
		free(buf);
		return false;
	}
	buf[len] = '\n';
	buf[len + 1] = '\0';

	Cbuf_AddText(buf);
	free(buf);
	Com_Printf("Loaded %s.cfg from bundle\n", basename);
	return true;
}

/*
 * Build the absolute path to <Quake2.app>/Contents/Resources/hd-pak.
 * Used by FS_InitFilesystem to inject the bundled HD texture pack into
 * the filesystem search chain — the engine searches it (in addition to
 * the user's baseq2/) when gl_retexturing is on and a hi-res TGA/JPG
 * replacement texture is looked up. This lets us ship a fat .app that
 * includes textures alongside the per-machine cfgs, so end users only
 * need to drop their own baseq2/pak*.pak next to the .app.
 *
 * Returns true and writes the path to `out` on success. Returns false
 * if we're not running from a bundle or the hd-pak subdirectory
 * doesn't exist (the latter is the expected case when no HD pack is
 * shipped — the engine then transparently falls back to the
 * lower-resolution textures inside the user's pak0/pak1).
 *
 * The function ONLY checks for the directory's existence; whether it
 * contains any actual TGA/JPG files is up to the gl_retexturing
 * lookup path. An empty hd-pak/ folder is a valid configuration —
 * future builds can ship one and it'll start working without an
 * engine change.
 */
qboolean
Q2_GetBundleHDPakPath(char *out, size_t outsz)
{
	struct stat st;

	CFBundleRef bundle = CFBundleGetMainBundle();
	if (!bundle)
	{
		return false;
	}

	CFURLRef url = CFBundleCopyResourceURL(bundle,
			CFSTR("hd-pak"), NULL, NULL);
	if (!url)
	{
		return false;
	}

	Boolean ok = CFURLGetFileSystemRepresentation(url, true,
			(UInt8 *)out, outsz);
	CFRelease(url);
	if (!ok)
	{
		return false;
	}

	/* Sanity-check existence as a directory. CFBundleCopyResourceURL
	 * sometimes returns a URL for a stat-able but missing target. */
	if (stat(out, &st) != 0 || !S_ISDIR(st.st_mode))
	{
		return false;
	}

	return true;
}
#endif

FILE *log_stats_file;
cvar_t *host_speeds;
cvar_t *log_stats;
cvar_t *developer;
cvar_t *modder;
cvar_t *timescale;
cvar_t *fixedtime;
#ifndef DEDICATED_ONLY
cvar_t *showtrace;
#endif
cvar_t *dedicated;

extern cvar_t *logfile_active;
extern jmp_buf abortframe; /* an ERR_DROP occured, exit the entire frame */
extern zhead_t z_chain;

static byte chktbl[1024] = {
	0x84, 0x47, 0x51, 0xc1, 0x93, 0x22, 0x21, 0x24, 0x2f, 0x66, 0x60, 0x4d, 0xb0, 0x7c, 0xda,
	0x88, 0x54, 0x15, 0x2b, 0xc6, 0x6c, 0x89, 0xc5, 0x9d, 0x48, 0xee, 0xe6, 0x8a, 0xb5, 0xf4,
	0xcb, 0xfb, 0xf1, 0x0c, 0x2e, 0xa0, 0xd7, 0xc9, 0x1f, 0xd6, 0x06, 0x9a, 0x09, 0x41, 0x54,
	0x67, 0x46, 0xc7, 0x74, 0xe3, 0xc8, 0xb6, 0x5d, 0xa6, 0x36, 0xc4, 0xab, 0x2c, 0x7e, 0x85,
	0xa8, 0xa4, 0xa6, 0x4d, 0x96, 0x19, 0x19, 0x9a, 0xcc, 0xd8, 0xac, 0x39, 0x5e, 0x3c, 0xf2,
	0xf5, 0x5a, 0x72, 0xe5, 0xa9, 0xd1, 0xb3, 0x23, 0x82, 0x6f, 0x29, 0xcb, 0xd1, 0xcc, 0x71,
	0xfb, 0xea, 0x92, 0xeb, 0x1c, 0xca, 0x4c, 0x70, 0xfe, 0x4d, 0xc9, 0x67, 0x43, 0x47, 0x94,
	0xb9, 0x47, 0xbc, 0x3f, 0x01, 0xab, 0x7b, 0xa6, 0xe2, 0x76, 0xef, 0x5a, 0x7a, 0x29, 0x0b,
	0x51, 0x54, 0x67, 0xd8, 0x1c, 0x14, 0x3e, 0x29, 0xec, 0xe9, 0x2d, 0x48, 0x67, 0xff, 0xed,
	0x54, 0x4f, 0x48, 0xc0, 0xaa, 0x61, 0xf7, 0x78, 0x12, 0x03, 0x7a, 0x9e, 0x8b, 0xcf, 0x83,
	0x7b, 0xae, 0xca, 0x7b, 0xd9, 0xe9, 0x53, 0x2a, 0xeb, 0xd2, 0xd8, 0xcd, 0xa3, 0x10, 0x25,
	0x78, 0x5a, 0xb5, 0x23, 0x06, 0x93, 0xb7, 0x84, 0xd2, 0xbd, 0x96, 0x75, 0xa5, 0x5e, 0xcf,
	0x4e, 0xe9, 0x50, 0xa1, 0xe6, 0x9d, 0xb1, 0xe3, 0x85, 0x66, 0x28, 0x4e, 0x43, 0xdc, 0x6e,
	0xbb, 0x33, 0x9e, 0xf3, 0x0d, 0x00, 0xc1, 0xcf, 0x67, 0x34, 0x06, 0x7c, 0x71, 0xe3, 0x63,
	0xb7, 0xb7, 0xdf, 0x92, 0xc4, 0xc2, 0x25, 0x5c, 0xff, 0xc3, 0x6e, 0xfc, 0xaa, 0x1e, 0x2a,
	0x48, 0x11, 0x1c, 0x36, 0x68, 0x78, 0x86, 0x79, 0x30, 0xc3, 0xd6, 0xde, 0xbc, 0x3a, 0x2a,
	0x6d, 0x1e, 0x46, 0xdd, 0xe0, 0x80, 0x1e, 0x44, 0x3b, 0x6f, 0xaf, 0x31, 0xda, 0xa2, 0xbd,
	0x77, 0x06, 0x56, 0xc0, 0xb7, 0x92, 0x4b, 0x37, 0xc0, 0xfc, 0xc2, 0xd5, 0xfb, 0xa8, 0xda,
	0xf5, 0x57, 0xa8, 0x18, 0xc0, 0xdf, 0xe7, 0xaa, 0x2a, 0xe0, 0x7c, 0x6f, 0x77, 0xb1, 0x26,
	0xba, 0xf9, 0x2e, 0x1d, 0x16, 0xcb, 0xb8, 0xa2, 0x44, 0xd5, 0x2f, 0x1a, 0x79, 0x74, 0x87,
	0x4b, 0x00, 0xc9, 0x4a, 0x3a, 0x65, 0x8f, 0xe6, 0x5d, 0xe5, 0x0a, 0x77, 0xd8, 0x1a, 0x14,
	0x41, 0x75, 0xb1, 0xe2, 0x50, 0x2c, 0x93, 0x38, 0x2b, 0x6d, 0xf3, 0xf6, 0xdb, 0x1f, 0xcd,
	0xff, 0x14, 0x70, 0xe7, 0x16, 0xe8, 0x3d, 0xf0, 0xe3, 0xbc, 0x5e, 0xb6, 0x3f, 0xcc, 0x81,
	0x24, 0x67, 0xf3, 0x97, 0x3b, 0xfe, 0x3a, 0x96, 0x85, 0xdf, 0xe4, 0x6e, 0x3c, 0x85, 0x05,
	0x0e, 0xa3, 0x2b, 0x07, 0xc8, 0xbf, 0xe5, 0x13, 0x82, 0x62, 0x08, 0x61, 0x69, 0x4b, 0x47,
	0x62, 0x73, 0x44, 0x64, 0x8e, 0xe2, 0x91, 0xa6, 0x9a, 0xb7, 0xe9, 0x04, 0xb6, 0x54, 0x0c,
	0xc5, 0xa9, 0x47, 0xa6, 0xc9, 0x08, 0xfe, 0x4e, 0xa6, 0xcc, 0x8a, 0x5b, 0x90, 0x6f, 0x2b,
	0x3f, 0xb6, 0x0a, 0x96, 0xc0, 0x78, 0x58, 0x3c, 0x76, 0x6d, 0x94, 0x1a, 0xe4, 0x4e, 0xb8,
	0x38, 0xbb, 0xf5, 0xeb, 0x29, 0xd8, 0xb0, 0xf3, 0x15, 0x1e, 0x99, 0x96, 0x3c, 0x5d, 0x63,
	0xd5, 0xb1, 0xad, 0x52, 0xb8, 0x55, 0x70, 0x75, 0x3e, 0x1a, 0xd5, 0xda, 0xf6, 0x7a, 0x48,
	0x7d, 0x44, 0x41, 0xf9, 0x11, 0xce, 0xd7, 0xca, 0xa5, 0x3d, 0x7a, 0x79, 0x7e, 0x7d, 0x25,
	0x1b, 0x77, 0xbc, 0xf7, 0xc7, 0x0f, 0x84, 0x95, 0x10, 0x92, 0x67, 0x15, 0x11, 0x5a, 0x5e,
	0x41, 0x66, 0x0f, 0x38, 0x03, 0xb2, 0xf1, 0x5d, 0xf8, 0xab, 0xc0, 0x02, 0x76, 0x84, 0x28,
	0xf4, 0x9d, 0x56, 0x46, 0x60, 0x20, 0xdb, 0x68, 0xa7, 0xbb, 0xee, 0xac, 0x15, 0x01, 0x2f,
	0x20, 0x09, 0xdb, 0xc0, 0x16, 0xa1, 0x89, 0xf9, 0x94, 0x59, 0x00, 0xc1, 0x76, 0xbf, 0xc1,
	0x4d, 0x5d, 0x2d, 0xa9, 0x85, 0x2c, 0xd6, 0xd3, 0x14, 0xcc, 0x02, 0xc3, 0xc2, 0xfa, 0x6b,
	0xb7, 0xa6, 0xef, 0xdd, 0x12, 0x26, 0xa4, 0x63, 0xe3, 0x62, 0xbd, 0x56, 0x8a, 0x52, 0x2b,
	0xb9, 0xdf, 0x09, 0xbc, 0x0e, 0x97, 0xa9, 0xb0, 0x82, 0x46, 0x08, 0xd5, 0x1a, 0x8e, 0x1b,
	0xa7, 0x90, 0x98, 0xb9, 0xbb, 0x3c, 0x17, 0x9a, 0xf2, 0x82, 0xba, 0x64, 0x0a, 0x7f, 0xca,
	0x5a, 0x8c, 0x7c, 0xd3, 0x79, 0x09, 0x5b, 0x26, 0xbb, 0xbd, 0x25, 0xdf, 0x3d, 0x6f, 0x9a,
	0x8f, 0xee, 0x21, 0x66, 0xb0, 0x8d, 0x84, 0x4c, 0x91, 0x45, 0xd4, 0x77, 0x4f, 0xb3, 0x8c,
	0xbc, 0xa8, 0x99, 0xaa, 0x19, 0x53, 0x7c, 0x02, 0x87, 0xbb, 0x0b, 0x7c, 0x1a, 0x2d, 0xdf,
	0x48, 0x44, 0x06, 0xd6, 0x7d, 0x0c, 0x2d, 0x35, 0x76, 0xae, 0xc4, 0x5f, 0x71, 0x85, 0x97,
	0xc4, 0x3d, 0xef, 0x52, 0xbe, 0x00, 0xe4, 0xcd, 0x49, 0xd1, 0xd1, 0x1c, 0x3c, 0xd0, 0x1c,
	0x42, 0xaf, 0xd4, 0xbd, 0x58, 0x34, 0x07, 0x32, 0xee, 0xb9, 0xb5, 0xea, 0xff, 0xd7, 0x8c,
	0x0d, 0x2e, 0x2f, 0xaf, 0x87, 0xbb, 0xe6, 0x52, 0x71, 0x22, 0xf5, 0x25, 0x17, 0xa1, 0x82,
	0x04, 0xc2, 0x4a, 0xbd, 0x57, 0xc6, 0xab, 0xc8, 0x35, 0x0c, 0x3c, 0xd9, 0xc2, 0x43, 0xdb,
	0x27, 0x92, 0xcf, 0xb8, 0x25, 0x60, 0xfa, 0x21, 0x3b, 0x04, 0x52, 0xc8, 0x96, 0xba, 0x74,
	0xe3, 0x67, 0x3e, 0x8e, 0x8d, 0x61, 0x90, 0x92, 0x59, 0xb6, 0x1a, 0x1c, 0x5e, 0x21, 0xc1,
	0x65, 0xe5, 0xa6, 0x34, 0x05, 0x6f, 0xc5, 0x60, 0xb1, 0x83, 0xc1, 0xd5, 0xd5, 0xed, 0xd9,
	0xc7, 0x11, 0x7b, 0x49, 0x7a, 0xf9, 0xf9, 0x84, 0x47, 0x9b, 0xe2, 0xa5, 0x82, 0xe0, 0xc2,
	0x88, 0xd0, 0xb2, 0x58, 0x88, 0x7f, 0x45, 0x09, 0x67, 0x74, 0x61, 0xbf, 0xe6, 0x40, 0xe2,
	0x9d, 0xc2, 0x47, 0x05, 0x89, 0xed, 0xcb, 0xbb, 0xb7, 0x27, 0xe7, 0xdc, 0x7a, 0xfd, 0xbf,
	0xa8, 0xd0, 0xaa, 0x10, 0x39, 0x3c, 0x20, 0xf0, 0xd3, 0x6e, 0xb1, 0x72, 0xf8, 0xe6, 0x0f,
	0xef, 0x37, 0xe5, 0x09, 0x33, 0x5a, 0x83, 0x43, 0x80, 0x4f, 0x65, 0x2f, 0x7c, 0x8c, 0x6a,
	0xa0, 0x82, 0x0c, 0xd4, 0xd4, 0xfa, 0x81, 0x60, 0x3d, 0xdf, 0x06, 0xf1, 0x5f, 0x08, 0x0d,
	0x6d, 0x43, 0xf2, 0xe3, 0x11, 0x7d, 0x80, 0x32, 0xc5, 0xfb, 0xc5, 0xd9, 0x27, 0xec, 0xc6,
	0x4e, 0x65, 0x27, 0x76, 0x87, 0xa6, 0xee, 0xee, 0xd7, 0x8b, 0xd1, 0xa0, 0x5c, 0xb0, 0x42,
	0x13, 0x0e, 0x95, 0x4a, 0xf2, 0x06, 0xc6, 0x43, 0x33, 0xf4, 0xc7, 0xf8, 0xe7, 0x1f, 0xdd,
	0xe4, 0x46, 0x4a, 0x70, 0x39, 0x6c, 0xd0, 0xed, 0xca, 0xbe, 0x60, 0x3b, 0xd1, 0x7b, 0x57,
	0x48, 0xe5, 0x3a, 0x79, 0xc1, 0x69, 0x33, 0x53, 0x1b, 0x80, 0xb8, 0x91, 0x7d, 0xb4, 0xf6,
	0x17, 0x1a, 0x1d, 0x5a, 0x32, 0xd6, 0xcc, 0x71, 0x29, 0x3f, 0x28, 0xbb, 0xf3, 0x5e, 0x71,
	0xb8, 0x43, 0xaf, 0xf8, 0xb9, 0x64, 0xef, 0xc4, 0xa5, 0x6c, 0x08, 0x53, 0xc7, 0x00, 0x10,
	0x39, 0x4f, 0xdd, 0xe4, 0xb6, 0x19, 0x27, 0xfb, 0xb8, 0xf5, 0x32, 0x73, 0xe5, 0xcb, 0x32
};

/* host_speeds times */
int time_before_game;
int time_after_game;
int time_before_ref;
int time_after_ref;

/*
 * For proxy protecting
 */
byte
COM_BlockSequenceCRCByte(byte *base, int length, int sequence)
{
	int n;
	int x;
	byte *p;
	byte chkb[60 + 4];
	unsigned short crc;
	byte r;

	if (sequence < 0)
	{
		Sys_Error("sequence < 0, this shouldn't happen\n");
	}

	p = chktbl + (sequence % (sizeof(chktbl) - 4));

	if (length > 60)
	{
		length = 60;
	}

	memcpy(chkb, base, length);

	chkb[length] = p[0];
	chkb[length + 1] = p[1];
	chkb[length + 2] = p[2];
	chkb[length + 3] = p[3];

	length += 4;

	crc = CRC_Block(chkb, length);

	for (x = 0, n = 0; n < length; n++)
	{
		x += chkb[n];
	}

	r = (crc ^ x) & 0xff;

	return r;
}

#ifndef DEDICATED_ONLY
void Key_Init(void);
void SCR_EndLoadingPlaque(void);
#endif

/*
 * Just throw a fatal error to
 * test error shutdown procedures
 */
void
Com_Error_f(void)
{
	Com_Error(ERR_FATAL, "%s", Cmd_Argv(1));
}

void
Qcommon_Init(int argc, char **argv)
{
	char *s;

	if (setjmp(abortframe))
	{
		Sys_Error("Error during initialization");
	}

	z_chain.next = z_chain.prev = &z_chain;

	/* prepare enough of the subsystems to handle
	   cvar and command buffer management */
	COM_InitArgv(argc, argv);

	Swap_Init();
	Cbuf_Init();

	Cmd_Init();
	Cvar_Init();

#ifndef DEDICATED_ONLY
	Key_Init();
#endif

	/* we need to add the early commands twice, because
	   a basedir or cddir needs to be set before execing
	   config files, but we want other parms to override
	   the settings of the config files */
	Cbuf_AddEarlyCommands(false);
	Cbuf_Execute();

	FS_InitFilesystem();

	Cbuf_AddText("exec default.cfg\n");
	Cbuf_AddText("exec yq2.cfg\n");
	Cbuf_AddText("exec config.cfg\n");

#if defined(__APPLE__) && !defined(DEDICATED_ONLY)
	/*
	 * PPC port — per-machine autoexec, layered on top of the standard
	 * default.cfg -> yq2.cfg -> config.cfg chain, but BEFORE the cmdline
	 * +set early-commands (so an explicit +set, e.g. from the bench
	 * scripts, still overrides) and BEFORE SV_Init()/CL_Init().
	 *
	 * Applying it HERE — before VID_Init loads the renderer — is LOAD-
	 * BEARING and the fix for the G3/Rage128 "start a game" crash. The
	 * cfgs use `set CVAR VALUE`, which CREATES each cvar if it does not
	 * exist yet, so renderer cvars (gl_picmip, gl_mode, ...) created here
	 * are picked up unchanged by ref_gl's Cvar_Get when it lazy-loads —
	 * identical mechanics to how config.cfg's saved renderer cvars already
	 * reach the first init. Crucially the VIDEO-MODE cvars (vid_fullscreen,
	 * vid_desktopfullscreen, gl_mode, gl_customwidth/height, gl_msaa_samples)
	 * are in the cvars BEFORE VID_Init's first GLimp_InitGraphics, so the
	 * renderer comes up in the FINAL mode on the first frame — no post-init
	 * gl_mode/vid_fullscreen change, hence no refresh-DLL reload
	 * (VID_LoadRefresh). That reload is FATAL on the Rage 128 / Panther:
	 * GLimp_Shutdown -> SDL_GL_SwapBuffers on a torn-down context, then a
	 * Com_Error(ERR_FATAL) cascade (see MISTAKES.md). The earlier "apply
	 * after CL_Init" placement set vid_fullscreen post-init and crashed the
	 * G3 on the first rendered frame ("start a new game"). Applying early is
	 * exactly what cmdline `+set` already does (early-commands, below),
	 * which is why bench / explicit +set fullscreen ALWAYS worked. Net
	 * result: per-machine defaults — including fullscreen + resolution —
	 * apply on the FIRST launch on every machine (G3/G4/G5/Intel), with
	 * built-in-screen boxes capturing their native desktop resolution.
	 *
	 * Two layers, "best on known machines, sane generic on everything
	 * else":
	 *
	 *   Layer 1 (per-arch baseline) — selected at COMPILE time, so the
	 *   right baseline is baked into the fat slice dyld actually runs on
	 *   the host (ppc970 on a G5, ppc7400 on a G4, ppc750 on a G3,
	 *   x86_64 on Intel). Guarantees ANY G3/G4/G5/Intel Mac gets sane
	 *   generic settings even if its specific hw.model isn't mapped.
	 *
	 *   Layer 2 (per-machine overlay) — selected at RUNTIME by hw.model,
	 *   layered AFTER the baseline so it wins on the known bench boxes.
	 *   The fat universal's per-slice dispatch can't tell intel-gma950
	 *   (GMA 950) from iMac19,1 (Pro 580X) — both are x86_64; nor among
	 *   the three G4s, nor a G5 from a G4 once both are running their
	 *   own slice. hw.model sysctl disambiguates: each known machine
	 *   gets its hand-tuned visual + resolution stack. Unknown models
	 *   keep just the Layer-1 baseline.
	 *
	 * -noarchautoexec cmdline arg suppresses BOTH layers — used by
	 * bench/screenshot scripts whose own +set / +cmd would otherwise be
	 * clobbered by the autoexec's production defaults.
	 */
	if (!COM_CheckParm("-noarchautoexec"))
	{
		/* Declarations first (C89, for the gcc-4.0 Panther/Tiger path). */
		static const struct { const char *model; const char *cfg; } q2_machine_map[] = {
			{ "PowerMac1,1",  "autoexec-g3-rage128"    },
			{ "PowerMac3,1",  "autoexec-g4-geforce2mx"    },
			{ "PowerMac3,5",  "autoexec-g4-radeon9000" },
			{ "PowerMac10,1", "autoexec-g4-radeon9200"     },
			{ "Macmini2,1",   "autoexec-intel-gma950"  },
			{ "iMac19,1",     "autoexec-x86-radeon580x"   },
			/*
			 * iMac G5 family (ppc970). 8,2 is the bench unit (17" ALS,
			 * Radeon 9600); 8,1 is the 2004 original and 12,1 the 2005
			 * iSight. All three need the overlay, not just the baseline:
			 * the ppc970 baseline asks for 1024x768, which on an R300
			 * iMac is a fullscreen MODE SWITCH — the one thing the
			 * Leopard Radeon 9600 driver cannot survive. The overlay's
			 * vid_desktopfullscreen turns that into a same-mode capture.
			 * A G5 left unmapped is therefore a hard hang, so map the
			 * whole family. (An NVIDIA-GPU G5 is not at risk but gets
			 * native res here too, which is what it wants anyway.)
			 */
			{ "PowerMac8,1",  "autoexec-g5-radeon9600-imac"     },
			{ "PowerMac8,2",  "autoexec-g5-radeon9600-imac"     },
			{ "PowerMac12,1", "autoexec-g5-radeon9600-imac"     },
			/*
			 * G5 Dual 2.7 tower (issue #54). One physical box, three OS
			 * partitions sharing this one hw.model (g5-tower-panther 10.3,
			 * g5-tower-tiger 10.4, g5-tower-leopard 10.5) — same one-model-one-cfg
			 * limit as PowerMac1,1 below. Had no overlay at all before
			 * #54, so it silently ran the generic ppc970 baseline's
			 * gl_flashblend 1; benched on g5-tower-tiger, disabling it is both
			 * the visual fix and ~1.8% faster here (see the overlay's own
			 * header for the numbers).
			 */
			{ "PowerMac7,3",  "autoexec-g5-radeon9600-tower"     },
			/*
			 * iMac G4 "sunflower" family (ppc7400). 4,2 = 15" Flat Panel
			 * 2002; 6,1 / 6,3 = the USB 2.0 15"/17"/20" models. Every one
			 * of these GPUs is GL 1.x fixed-function and non-R300, so
			 * there is no mode-switch hazard. UNTESTED — no iMac G4 in
			 * the fleet; a wrong model id just falls back to the ppc7400
			 * baseline, which is safe.
			 */
			{ "PowerMac4,2",  "autoexec-g4-imac"     },
			{ "PowerMac6,1",  "autoexec-g4-imac"     },
			{ "PowerMac6,3",  "autoexec-g4-imac"     },
		};
		char model[64];
		size_t mlen = sizeof(model);
		size_t i;
		int mapped = 0;

		/*
		 * Layer 0: shared default control scheme (WASD + mouse-look,
		 * A/D strafe — parity with the QuakeSpasm fleet build). Execed
		 * FIRST so the per-arch baseline / per-machine overlay below
		 * could still override a key; none do. Universal, machine-
		 * independent, so it lives in one file rather than duplicated
		 * into every baseline cfg.
		 */
		Q2_ExecConfigFromBundle("autoexec-controls");

		/*
		 * Layer 1: generic per-arch baseline. The ppc970 slice ALSO
		 * defines __VEC__ (the 970 has AltiVec), so it must be checked
		 * FIRST via the Q2_ARCH_PPC970 build macro — Apple gcc emits no
		 * __ppc970__ predefined macro for -mcpu=970, so without the
		 * explicit -DQ2_ARCH_PPC970 flag (set by scripts/build.sh's g5
		 * case) the 970 slice would be indistinguishable from the 7400
		 * slice and fall into the ppc7400 branch below.
		 */
#if defined(Q2_ARCH_PPC970)
		Q2_ExecConfigFromBundle("autoexec-ppc970");
#elif defined(__VEC__) || defined(__ALTIVEC__)
		Q2_ExecConfigFromBundle("autoexec-ppc7400");
#elif defined(__ppc__) || defined(__POWERPC__) || defined(__powerpc__)
		Q2_ExecConfigFromBundle("autoexec-ppc750");
#elif defined(__x86_64__)
		Q2_ExecConfigFromBundle("autoexec-x86_64");
#elif defined(__i386__)
		/* The 2006 Core Solo / Core Duo machines, which have no 64-bit
		 * mode and so are never handed the x86_64 slice. */
		Q2_ExecConfigFromBundle("autoexec-i386");
#elif defined(__aarch64__) || defined(__arm64__)
		/* Apple Silicon. Rosetta 2 would run the x86_64 slice, but dyld
		 * prefers a native arm64 member whenever the fat carries one, so
		 * this is what an M-series Mac actually executes. It is also the
		 * only slice that does not link a real SDL 1.2: see
		 * docs/adr/0015. */
		Q2_ExecConfigFromBundle("autoexec-arm64");
#endif

		/* Layer 2: per-machine overlay, picked by hw.model at runtime.
		 * -nomachineoverlay skips it, to measure the GPU tier on a
		 * mapped bench Mac (#87). */
		memset(model, 0, sizeof(model));
		if (!COM_CheckParm("-nomachineoverlay") &&
			sysctlbyname("hw.model", model, &mlen, NULL, 0) == 0)
		{
			for (i = 0; i < sizeof(q2_machine_map)/sizeof(q2_machine_map[0]); i++)
			{
				if (strcmp(model, q2_machine_map[i].model) == 0)
				{
					Q2_ExecConfigFromBundle(q2_machine_map[i].cfg);
					mapped = 1;
					break;
				}
			}
		}

		/*
		 * Layer 2b (#87): no overlay matched, so pick a GPU tier from the
		 * display's CGL renderer, which is known before VID_Init. Only
		 * measured classes get a tier; anything else keeps the Layer-1
		 * baseline. A tier cfg declares q2_overlay_gpu like an overlay, so
		 * R_Init still drops it if the live GL_RENDERER disagrees.
		 */
		if (!mapped)
		{
			unsigned long family = 0, vram = 0;
			const char *tier = NULL;

			if (Q2_MainRendererInfo(&family, &vram))
			{
#if defined(Q2_ARCH_PPC970)
				/* Radeon 9500-9800 / X600-X850 (R300/R420) with 128 MB+ on a
				 * G5: the G5 tower's measured profile (#86). */
				if (family == 0x00021800 && vram >= 128)
					tier = "autoexec-gpu-r300-g5";
#endif
				Cvar_Get("q2_gpu", va("0x%08lx %luMB %s", family, vram,
					tier ? tier : "no tier"), CVAR_NOSET);
			}
			if (tier)
			{
				Q2_ExecConfigFromBundle(tier);
				mapped = 1;
			}
		}

		/*
		 * UNMAPPED hardware (issue #32): no per-machine overlay matched,
		 * so this Mac is running the conservative Layer-1 baseline alone —
		 * which on the PPC arches leaves the cheap per-frame surface
		 * effects (gl_glows / gl_trans_lighting / gl_caustics) OFF because
		 * a generic GPU can't be assumed capable from CPU arch alone. The
		 * GPU CAN be identified, but only after the GL context exists,
		 * which is long after this point. So: queue a marker cvar the
		 * renderer reads back in R_Init after GL_RENDERER is known, where
		 * it nudges those effect cvars on for recognised-capable GPU
		 * families (r_main.c). Queued through Cbuf like the cfg layers so
		 * a cmdline +set (early commands, below) still overrides it.
		 * MAPPED machines run the probe too (issue #79): 2 marks "an
		 * overlay ran". Each overlay declares the GPU it was measured on
		 * (q2_overlay_gpu); the renderer keeps the hand-benched values
		 * only when the live GL_RENDERER matches, and otherwise drops to
		 * the capability tier. A model number is identity, not capability,
		 * so it refines the probe rather than replacing it (ADR 0010).
		 */
		Cbuf_AddText(mapped ? "set q2_autotier 2\n" : "set q2_autotier 1\n");
	}
#endif

	Cbuf_AddEarlyCommands(true);
	Cbuf_Execute();

	/* init commands and vars */
	Cmd_AddCommand("z_stats", Z_Stats_f);
	Cmd_AddCommand("error", Com_Error_f);

	host_speeds = Cvar_Get("host_speeds", "0", 0);
	log_stats = Cvar_Get("log_stats", "0", 0);
	developer = Cvar_Get("developer", "0", 0);
	modder = Cvar_Get("modder", "0", 0);
	timescale = Cvar_Get("timescale", "1", 0);
	fixedtime = Cvar_Get("fixedtime", "0", 0);
	logfile_active = Cvar_Get("logfile", "1", CVAR_ARCHIVE);
#ifndef DEDICATED_ONLY
	showtrace = Cvar_Get("showtrace", "0", 0);
#endif

#ifdef DEDICATED_ONLY
	dedicated = Cvar_Get("dedicated", "1", CVAR_NOSET);
#else
	dedicated = Cvar_Get("dedicated", "0", CVAR_NOSET);
#endif

	s = va("%s %s %s %s", VERSION, CPUSTRING, __DATE__, BUILDSTRING);
	Cvar_Get("version", s, CVAR_SERVERINFO | CVAR_NOSET);

	if (dedicated->value)
	{
		Cmd_AddCommand("quit", Com_Quit);
	}

	Sys_Init();
	NET_Init();
	Netchan_Init();
	SV_Init();
#ifndef DEDICATED_ONLY
	CL_Init();
#endif

	/* add + commands from command line */
	if (!Cbuf_AddLateCommands())
	{
		/* if the user didn't give any commands, run default action */
		if (!dedicated->value)
		{
			Cbuf_AddText("d1\n");
		}
		else
		{
			Cbuf_AddText("dedicated_start\n");
		}

		Cbuf_Execute();
	}
#ifndef DEDICATED_ONLY
	else
	{
		/* the user asked for something explicit
		   so drop the loading plaque */
		SCR_EndLoadingPlaque();
	}
#endif

	Com_Printf("==== Yamagi Quake II Initialized ====\n\n");
	Com_Printf("*************************************\n\n");
}

void
Qcommon_Frame(int msec)
{
	char *s;

#ifndef DEDICATED_ONLY
	int time_before = 0;
	int time_between = 0;
	int time_after;
#endif

	if (setjmp(abortframe))
	{
		return; /* an ERR_DROP was thrown */
	}

	if (log_stats->modified)
	{
		log_stats->modified = false;

		if (log_stats->value)
		{
			if (log_stats_file)
			{
				fclose(log_stats_file);
				log_stats_file = 0;
			}

			log_stats_file = fopen("stats.log", "w");

			if (log_stats_file)
			{
				fprintf(log_stats_file, "entities,dlights,parts,frame time\n");
			}
		}
		else
		{
			if (log_stats_file)
			{
				fclose(log_stats_file);
				log_stats_file = 0;
			}
		}
	}

	if (fixedtime->value)
	{
		msec = fixedtime->value;
	}
	else if (timescale->value)
	{
		msec *= timescale->value;

		if (msec < 1)
		{
			msec = 1;
		}
	}

#ifndef DEDICATED_ONLY
	if (showtrace->value)
	{
		extern int c_traces, c_brush_traces;
		extern int c_pointcontents;

		Com_Printf("%4i traces  %4i points\n", c_traces, c_pointcontents);
		c_traces = 0;
		c_brush_traces = 0;
		c_pointcontents = 0;
	}
#endif

	do
	{
		s = Sys_ConsoleInput();

		if (s)
		{
			Cbuf_AddText(va("%s\n", s));
		}
	}
	while (s);

	Cbuf_Execute();

#ifndef DEDICATED_ONLY
	if (host_speeds->value)
	{
		time_before = Sys_Milliseconds();
	}
#endif

	SV_Frame(msec);

#ifndef DEDICATED_ONLY
	if (host_speeds->value)
	{
		time_between = Sys_Milliseconds();
	}

	CL_Frame(msec);

	if (host_speeds->value)
	{
		int all, sv, gm, cl, rf;

		time_after = Sys_Milliseconds();
		all = time_after - time_before;
		sv = time_between - time_before;
		cl = time_after - time_between;
		gm = time_after_game - time_before_game;
		rf = time_after_ref - time_before_ref;
		sv -= gm;
		cl -= rf;
		Com_Printf("all:%3i sv:%3i gm:%3i cl:%3i rf:%3i\n",
				all, sv, gm, cl, rf);
	}
#endif
}

void
Qcommon_Shutdown(void)
{
}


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
 * This file is the starting point of the program and implements
 * the main loop
 *
 * =======================================================================
 */

#include <fcntl.h>
#include <locale.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <signal.h>
#include <unistd.h>

#include "../../common/header/common.h"
#include "header/unix.h"

#if defined(__APPLE__) && !defined(DEDICATED_ONLY)
#include <SDL/SDL.h>
#endif

/* arm64 and Intel (x86_64/i386) only, never PowerPC. PowerPC's 10.3/10.4 SDKs
 * declare _NSGetExecutablePath with an `unsigned long *` second argument
 * rather than `uint32_t *`, and have no PATH_MAX in scope here, so compiling
 * it there just breaks the PowerPC build for no gain. PowerPC and Intel both
 * link a real SDL 1.2, whose SDLMain.m has its own chdir, gated on gFinderLaunch
 * -- which SDLMain.m sets only when argv[1] starts with "-psn", the process-
 * serial-number argument LaunchServices stopped passing somewhere around
 * 10.9. PowerPC's Panther/Tiger LaunchServices still passes it, so that path
 * still works there, but a modern Finder/`open` launch on Intel (measured on
 * x86-radeon580x, 15.7 Sequoia: `open` returns 0, the process runs, but
 * VID_LoadRefresh's basedir "." resolves against whatever cwd LaunchServices
 * gave the process -- not the app bundle -- so dlopen("./ref_gl.so", ...)
 * fails, every entry in the renderer export table `re` stays NULL, and the
 * engine spins at 100% CPU with no window ever created) never sets
 * gFinderLaunch, so the chdir SDLMain.m thinks it did never happens. Doing it
 * here instead, unconditionally and independent of gFinderLaunch, fixes every
 * launch path on every OS the Intel slices actually ship on. Issue #35. */
#if defined(__APPLE__) && (defined(__aarch64__) || defined(__arm64__) || \
                           defined(__x86_64__) || defined(__i386__))
#include <mach-o/dyld.h>
#include <limits.h>
#include <libgen.h>
#ifndef DEDICATED_ONLY	/* q2ded links no CoreFoundation and is never a Finder-launched app */
#define OSX_UNTRANSLOCATE 1
#include <dlfcn.h>
#include <CoreFoundation/CoreFoundation.h>

/*
 * Gatekeeper App Translocation (macOS 10.12+): a quarantined .app that Finder
 * has not moved on its own is run from a random read-only mount,
 * /private/var/folders/.../AppTranslocation/<uuid>/d/Quake2.app, holding the
 * .app and nothing else. The DMG ships a Quake2 FOLDER (app + ref_gl.so +
 * baseq2/), so until the quarantine flag is cleared the chdir below lands in
 * that mount and neither the renderer nor the paks are found.
 *
 * SecTranslocateIsTranslocatedURL / SecTranslocateCreateOriginalPathForURL
 * (Security.framework, 10.12+) map the mount back to the real location. They
 * are looked up with dlsym, never linked, so the Lion/i386 slices still build
 * on SDKs that predate them; on an OS without them dlsym returns NULL, which
 * is fine because nothing is translocated there. CFErrorRef is spelled void*.
 *
 * Writes the original path of `app` into `out` and returns 1 only when `app`
 * was translocated and resolved.
 */
static int
OSX_Untranslocate(const char *app, char *out, size_t outsz)
{
	typedef Boolean (*is_t)(CFURLRef, Boolean *, void *);
	typedef CFURLRef (*orig_t)(CFURLRef, void *);
	void *sec;
	is_t is_translocated;
	orig_t create_original;
	CFURLRef url, original;
	Boolean translocated = false;
	int ok = 0;

	sec = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY);
	if (sec == NULL)
	{
		return 0;
	}

	is_translocated = (is_t)dlsym(sec, "SecTranslocateIsTranslocatedURL");
	create_original = (orig_t)dlsym(sec, "SecTranslocateCreateOriginalPathForURL");
	url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)app, strlen(app), true);

	if (url && is_translocated && create_original &&
	    is_translocated(url, &translocated, NULL) && translocated)
	{
		original = create_original(url, NULL);
		if (original)
		{
			ok = CFURLGetFileSystemRepresentation(original, true, (UInt8 *)out, outsz) ? 1 : 0;
			CFRelease(original);
		}
	}

	if (url)
	{
		CFRelease(url);
	}
	dlclose(sec);
	return ok;
}

/*
 * Translocated and unresolved: try the other two places a player may keep
 * the game, else say plainly what to do (a CoreFoundation notice works
 * before SDL has a window). Returns the directory to use, or NULL.
 */
static const char *
OSX_TranslocationFallback(void)
{
	static char cand[PATH_MAX];
	char probe[PATH_MAX];
	const char *home = getenv("HOME");
	struct stat st;

	snprintf(cand, sizeof(cand), "%s/Library/Application Support/Quake2", home ? home : "");
	snprintf(probe, sizeof(probe), "%s/ref_gl.so", cand);
	if (stat(probe, &st) == 0)
	{
		return cand;
	}

	snprintf(cand, sizeof(cand), "/Applications/Quake2");
	snprintf(probe, sizeof(probe), "%s/ref_gl.so", cand);
	if (stat(probe, &st) == 0)
	{
		return cand;
	}

	printf("Quake II: macOS is running Quake2.app from a temporary copy (App Translocation)\n");
	CFUserNotificationDisplayNotice(0, kCFUserNotificationStopAlertLevel, NULL, NULL, NULL,
		CFSTR("Quake II cannot find its game folder"),
		CFSTR("macOS is running Quake2.app from a temporary read-only copy, so it cannot see "
		      "ref_gl.so and baseq2 next to it.\n\nDouble-click \"Fix and Install.command\" in "
		      "the Quake2 folder once, or move the whole Quake2 folder to /Applications with "
		      "the Finder, then open Quake2.app again."),
		NULL);
	return NULL;
}
#endif /* !DEDICATED_ONLY */

/*
 * Put the process in the directory that holds the .app bundle.
 *
 * Quake II loads its renderer from basedir, and basedir defaults to "." (see
 * VID_LoadRefresh in backends/generic/vid.c):
 *
 *     path = Cvar_Get("basedir", ".", CVAR_NOSET)->string;
 *     snprintf(fn, MAX_OSPATH, "%s/%s", path, name);
 *
 * so the working directory decides whether ref_gl.so is found at all. Launched
 * from Finder the working directory is "/", so it looks for /ref_gl.so, fails,
 * and every entry in the renderer export table `re` stays NULL. Nothing reports
 * an error: the engine runs on, spinning at 100% CPU, until SCR_UpdateScreen
 * calls through the table and jumps to address 0.
 *
 * SDL 1.2's SDLMain.m already does this chdir, which is why PowerPC and Intel
 * were fine. The arm64 slice links sdl12-compat instead, and that does not use
 * SDL 1.2's Cocoa entry point, so setupWorkingDirectory never ran and Quake II
 * could only start from a terminal already sitting in the game folder.
 *
 * Doing it here rather than relying on any SDL main hook makes it true for
 * every architecture and every way of launching. Only applied when the
 * executable really is inside a .app; a plain command-line run is left alone so
 * `./quake2` from some other directory still behaves as the user asked.
 */
static void
OSX_ChdirToBundleParent(void)
{
	char exe[PATH_MAX];
	uint32_t size = sizeof(exe);
	char *p;

	if (_NSGetExecutablePath(exe, &size) != 0)
	{
		return;         /* path longer than PATH_MAX; leave the cwd alone */
	}

	/* .../Foo.app/Contents/MacOS/quake2 -> strip four components */
	p = realpath(exe, NULL);
	if (p == NULL)
	{
		return;
	}

	{
		char *dir = p;
		int i;

		for (i = 0; i < 4; i++)
		{
			char *slash = strrchr(dir, '/');

			if (slash == NULL)
			{
				free(p);
				return;
			}

			*slash = '\0';
		}

		/* Only move if we really came out of a bundle. */
		if (strstr(p, ".app") != NULL || strstr(exe, ".app/Contents/MacOS/") != NULL)
		{
			/* Translocated: dir is the throwaway mount. Resolve the .app
			 * (the unit macOS translocates) and use its real parent. The
			 * loop above overwrote each '/' with '\0', so the component
			 * right after dir's terminator is the "Quake2.app" name. */
#ifdef OSX_UNTRANSLOCATE
			char real[PATH_MAX];

			if (strstr(dir, "/AppTranslocation/") != NULL)
			{
				char app[PATH_MAX];
				const char *fallback;

				snprintf(app, sizeof(app), "%s/%s", dir, dir + strlen(dir) + 1);
				if (OSX_Untranslocate(app, real, sizeof(real)) && strrchr(real, '/') != NULL)
				{
					printf("Quake II: App Translocation, resolved %s\n", real);
					*strrchr(real, '/') = '\0';
					dir = real;
				}
				else if ((fallback = OSX_TranslocationFallback()) != NULL)
				{
					printf("Quake II: App Translocation, using %s\n", fallback);
					snprintf(real, sizeof(real), "%s", fallback);
					dir = real;
				}
			}
#endif

			if (chdir(dir) != 0)
			{
				printf("Quake II: could not chdir to %s\n", dir);
			}
		}
	}

	free(p);
}
#endif /* __APPLE__ && arm64 */

extern volatile sig_atomic_t quitnextframe;

int
main(int argc, char **argv)
{
	int time, oldtime, newtime;

	/* Line buffer stdout before anything is printed.
	 *
	 * When stdout is a pipe rather than a tty, libc fully buffers it and holds
	 * output until 4 KB accumulates. A dedicated server running normally never
	 * produces 4 KB quickly, so `journalctl -u q2ded` shows only systemd's own
	 * two lines: no banner, no "execing server.cfg", no errors at all.
	 *
	 * Measured cost of not doing this: a server that had failed to load its
	 * game DLL and was spinning at 90% of a core reported `active` with an open
	 * UDP socket the whole time, while the engine was printing
	 *
	 *     LoadLibrary (.../baseq2/game.so): cannot open shared object file
	 *     ERROR: failed to load game DLL
	 *
	 * into a buffer nobody ever saw. Confirming it needed the unit stopped and
	 * the binary re-run by hand under `stdbuf -o0`.
	 *
	 * Free on a tty, where line buffering is already the default. Issue #11.
	 */
	setvbuf(stdout, NULL, _IOLBF, 0);

#if defined(__APPLE__) && (defined(__aarch64__) || defined(__arm64__) || \
                           defined(__x86_64__) || defined(__i386__))
	OSX_ChdirToBundleParent();
#endif

	/* register signal handler */
	registerHandler();

	/* Prevent running Quake II as root. Only very mad
	   minded or stupid people even think about it. :) */
	if (getuid() == 0)
	{
		printf("Quake II shouldn't be run as root! Backing out to save your ass. If\n");
		printf("you really know what you're doing, edit src/unix/main.c and remove\n");
		printf("this check. But don't complain if Quake II eats your dog afterwards!\n");

		return 1;
	}

	/* Enforce the real UID to
	   prevent setuid crap */
	if (getuid() != geteuid())
	{
		printf("The effective UID is not the real UID! Your binary is probably marked\n");
		printf("'setuid'. That is not good idea, please fix it :) If you really know\n");
		printf("what you're doin edit src/unix/main.c and remove this check. Don't\n");
		printf("complain if Quake II eats your dog afterwards!\n");

		return 1;
	}

	/* enforce C locale */
	setenv("LC_ALL", "C", 1);

	printf("\nYamagi Quake II v%s\n", VERSION);
	printf("=====================\n\n");

#ifndef DEDICATED_ONLY
	printf("Client build options:\n");
#ifdef CDA
	printf(" + CD audio\n");
#else
	printf(" - CD audio\n");
#endif
#ifdef OGG
	printf(" + OGG/Vorbis\n");
#else
	printf(" - OGG/Vorbis\n");
#endif
#ifdef USE_OPENAL
	printf(" + OpenAL audio\n");
#else
	printf(" - OpenAL audio\n");
#endif
#ifdef ZIP
	printf(" + Zip file support\n");
#else
	printf(" - Zip file support\n");
#endif
#endif

	printf("Platform: %s\n", BUILDSTRING);
	printf("Architecture: %s\n", CPUSTRING);

	/* Seed PRNG */
	randk_seed();

	/* Initialze the game */
	Qcommon_Init(argc, argv);

	/* Do not delay reads on stdin*/
	fcntl(fileno(stdin), F_SETFL, fcntl(fileno(stdin), F_GETFL, NULL) | FNDELAY);

	oldtime = Sys_Milliseconds();

	/* The legendary Quake II mainloop */
	while (1)
	{
		/* A SIGTERM, SIGINT, SIGHUP or SDL_QUIT asked for a quit. Checked
		   here, not in Qcommon_Frame, so it fires in every state (finished
		   timedemo, console redraw after ERR_DROP). Com_Quit exits, so a
		   repeated signal while quitting only sets the flag again. */
		if (quitnextframe)
		{
			Com_Quit();
		}

		/* find time spent rendering last frame */
		do
		{
			newtime = Sys_Milliseconds();
			time = newtime - oldtime;
		}
		while (time < 1);

		Qcommon_Frame(time);
		oldtime = newtime;
	}

	return 0;
}


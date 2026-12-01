Quake II — Old-Mac fat build (@VERSION@)
=======================================

A yquake2 5.11 fork tuned to look as good as possible while staying playable
on retro Macs from 1999 to today. ONE universal binary carrying SIX code
slices; the right slice and the right per-machine visual/perf config are both
picked automatically at launch.

WHICH MAC OS EACH CPU NEEDS
---------------------------
dyld picks a slice by CPU alone — the OS floor plays no part in the choice, so
a Mac running an OS older than its slice needs gets that slice anyway and won't
launch. The real floors:

   G3 (750)                 10.3.9 Panther or later
   G4 (7400/7450/7447A)     10.3.9 Panther or later
   G5 (970)                 10.5 Leopard  — a G5 on 10.3/10.4 is NOT supported
   Intel, 32-bit (i386)     10.4 Tiger or later
   Intel, 64-bit (x86_64)   10.6 Snow Leopard or later
   Apple Silicon (arm64)    11 Big Sur or later

G4 on Panther and 32-bit Intel remain built but untested on hardware.
Snow Leopard is tested on the Intel mini.

The i386 slice covers the 2006 Core Solo and Core Duo Macs, the only Intel
Macs with no 64-bit mode. Apple Silicon runs its own native arm64 slice, not
Rosetta 2.

INSTALL
-------
1. If /Applications/Quake2 already exists, rename that whole folder as a dated
   backup (or move it to the Trash). Do not merge a new build into it.
2. Drag the "Quake2" folder from this window onto your Applications folder, so
   you get /Applications/Quake2 with these inside:
       Quake2.app     (the game: the renderer and game code are inside it)
       baseq2/        (put your game data here)
       README.txt, CONTROLS.txt
3. Add your Quake II data — copy your retail pak files and player models:
       /Applications/Quake2/baseq2/pak0.pak           (required — main game data)
       /Applications/Quake2/baseq2/pak1.pak pak2.pak (3.20 point release)
       /Applications/Quake2/baseq2/players/           (REQUIRED for player models
                                                      and skins — copy the whole
                                                      players/ folder from your
                                                      retail install. Without it
                                                      multiplayer models will be
                                                      missing or invisible.)
       /Applications/Quake2/baseq2/video/             (cinematics — optional)
   Retail Quake II is on Steam and GOG. The players/ folder is inside your
   retail baseq2/ directory alongside the pak files.
4. Double-click Quake2.app.

The final layout:
   /Applications/Quake2/Quake2.app
   /Applications/Quake2/baseq2/pak0.pak (+ pak1, pak2, players/, video/)

Nothing else is loose: the renderer (ref_gl.so), the game code (game.so) and the
dedicated server (q2ded) are all inside Quake2.app, under Contents/MacOS, so the
app's one signature covers them. Only a mod you add yourself (a folder beside
baseq2 with its own game.so) is loaded from outside the app.

q2ded is the dedicated server, for hosting a game without playing; you do not
need it to play. To run it, open Terminal, cd to /Applications/Quake2, and run
Quake2.app/Contents/MacOS/q2ded +set dedicated 1 +map q2dm1

APPLE SILICON AND MODERN macOS
------------------------------
Put the game folder at /Applications/Quake2 and run it from there.

That is not a style preference. macOS grants privacy permissions against a
program's identity and location, and a game folder sitting on the Desktop or
in Documents is inside a protected location, so every launch re-asks for
access to it. /Applications is outside those locations, so the prompts stop.

The bundle is ad-hoc signed, which gives it a stable identity for the same
reason. See GATEKEEPER below.

Do not upgrade by copying the new files over an old install with cp. macOS
caches the code-signature validation of the file that was there before, and the
replacement then fails page validation and is killed at load with
"CODESIGNING / Invalid Page". Rename the existing /Applications/Quake2 folder
as a backup, create a fresh /Applications/Quake2, then copy the new
ones in. Your pak files and saves are untouched either way.

DEFAULT CONTROLS
----------------
Move W A S D, or the arrow keys (up/down move, left/right strafe). Mouse look is
on and not inverted; MOUSE1 or CTRL fires; SPACE jumps; C crouches; SHIFT
walks/runs. Weapons 1-0, / or the mouse wheel for next/previous; TAB inventory,
ENTER use item, [ and ] cycle items, BACKSPACE drop; T chat, Y team chat;
F1 help computer; ESC menu; F5 / F9 quick save / load; F12 screenshot.
(The full table is docs/CONTROLS.md in the project repo.)

GATEKEEPER (modern macOS)
-------------------------
The bundle is ad-hoc signed but not notarized (no paid Apple Developer ID), so
macOS quarantines whatever you download. The first time you run anything not
notarized from a new location -- the app -- right-click it
and choose Open instead of double-clicking; that one click can't be removed
without notarization we don't have. Not needed on Panther / Tiger / Lion, which
predate Gatekeeper.

PER-MACHINE CONFIG
------------------
The app detects the Mac it's on (sysctl hw.model) and applies a hand-tuned
visual + performance config — anisotropic filtering, trilinear, alias
drop-shadows, linear fog, world decals, energy-shell glow, lightmapped glass,
water caustics, and more on the machines that can afford them; leaner settings
where they can't. Every knob is a runtime cvar or launch -flag, so nothing is
locked in.

Project: https://github.com/matthewdeaves/old-mac-quake2
Known issue: bloom can leave a small processing image visible in the border
when viewsize is below 100. Use viewsize 100 with bloom, or disable gl_bloom.
The experimental gl_scene_resolve mode remains off by default and is not
supported on Apple Silicon or the G3.
License: GPL-2.0-or-later (see the project repo).

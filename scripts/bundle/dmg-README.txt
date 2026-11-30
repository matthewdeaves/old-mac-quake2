Quake II — Old-Mac fat build (@VERSION@)
=======================================

On macOS 10.12+ (incl. Apple Silicon), if the game can't find its data or won't
open, double-click "Fix and Install.command" once (it clears the download
quarantine flag on the installed folder, then launches the game).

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
   backup. Do not merge a new build into it.
2. Make a fresh /Applications/Quake2 folder.
3. Copy EVERYTHING from this disk image into that folder:
       Quake2.app
       ref_gl.so
       q2ded
       baseq2/        (contains game.so)
4. Add your Quake II data — copy your retail pak files and player models:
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
5. Double-click "Fix and Install.command" the first time (clears the download
   quarantine flag so Gatekeeper doesn't block the game, then launches it —
   opens a Terminal window, one click, no typing). After that, Quake2.app
   itself double-clicks normally.
   On 10.6 and earlier (every PowerPC Mac, and any pre-Lion Intel one) this
   step does not apply at all — those System versions have no Gatekeeper or
   download-quarantine flag to clear. Just double-click Quake2.app directly;
   running "Fix and Install.command" there is harmless but does nothing, and
   says so if you do run it.

The final layout:
   /Applications/Quake2/Quake2.app
   /Applications/Quake2/ref_gl.so
   /Applications/Quake2/q2ded
   /Applications/Quake2/Fix and Install.command
   /Applications/Quake2/clear-launch-quarantine.sh
   /Applications/Quake2/baseq2/game.so
   /Applications/Quake2/baseq2/pak0.pak (+ pak1, pak2, players/, video/)

APPLE SILICON AND MODERN macOS
------------------------------
Put the game folder at /Applications/Quake2 and run it from there.

That is not a style preference. macOS grants privacy permissions against a
program's identity and location, and a game folder sitting on the Desktop or
in Documents is inside a protected location, so every launch re-asks for
access to it. /Applications is outside those locations, so the prompts stop.

The bundle is ad-hoc signed, which gives it a stable identity for the same
reason. Downloaded copies still carry the quarantine flag, so the first
launch needs "Fix and Install.command" (see INSTALL step 5) — it clears the
flag and launches in one double-click. (Not needed on Panther / Tiger / Lion.)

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

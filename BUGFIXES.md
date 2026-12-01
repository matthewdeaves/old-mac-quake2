# Bugfixes

Search by ticket or date; entries are newest first.
Archive: `docs/archive/`.
Dates added to undated accounts identify their recorded evidence or first Git record, not a newly inferred incident date.

## 2026-12-01 make-dmg.sh leaked a mounted image on the Tiger DMG host every run
The end-to-end verify step took the device from line 1 of `hdiutil attach`. On Tiger that line is "Checksumming Driver Descriptor Map ...", so `hdiutil detach` got "Checksumming", failed silently (`|| true`), and each run left its image mounted on the DMG host (one Tiger host had six Quake2 OldMac volumes). It now takes the first `/dev/disk` line. Verified on Tiger with a captured attach output.

## 2026-12-01 SDL.framework root left untidy when the image is staged without codesign (2.16.2)
`sign-bundle.sh` moved the stray files at the framework root (License.rtf, ReadMe.txt, UniversalBinaryNotes.rtf) under `Versions/A/Resources` only when `codesign` was present. A DMG staged on Linux kept them at the root, and the later Developer ID signing on a Mac would refuse the framework ("unsealed contents present in the root directory"). The tidy now runs on every staging, before the codesign check.

## 2026-12-01 Notarisation: Intel slices against the 10.10 SDK (2.16.2)
The 2.16.1 Intel slices (quake2, q2ded, ref_gl.so, game.so, and both Intel slices of `SDL.framework`) had no `LC_VERSION_MIN_MACOSX`: Lion's clang 1.7 and ld64-97 linked them with no `-isysroot`. The notary accepted that, but it is a loophole, and `notary-precheck.sh` fails it ("no version load command"). Fix: `build.sh` builds the `lion` and `i386` targets with Xcode 4.6.3's clang 4.2 and ld64-136 against the real `~/local/sdks/MacOSX10.10.sdk` on the build mini. Floors unchanged (i386 10.4, x86_64 10.6); each slice now records minos 10.4 or 10.6 and sdk 10.10 and links libSystem 1213. Nothing edits a load command afterwards. clang 4.2 cannot parse the 10.10 Foundation headers (`NS_RETURNS_INNER_POINTER` on `@property`), so the build writes a private `NSObjCRuntime.h` with only that ARC-only macro blanked, outside the SDK, found first with `-I`; this code is not ARC.
`SDL.framework`'s i386 and x86_64 slices are rebuilt from matthewdeaves/SDL-1.2 `retro/intel-sdk1010` (tag `retro/intel-sdk1010-base`: SDL 1.2.15, the 32-bpp fix, upstream's two 10.9 SDK palette fixes, no iconv because Tiger's libiconv is compat 5.0.0). Its ppc and arm64 slices are now the signed bytes 2.16.1 shipped (the repo copy had an unsigned arm64 slice, which a DMG made without codesign would ship, and the notary refuses).
`cl_watchlink.c` chose the 10.5+ `DNSServiceGetAddrInfo` by SDK version; against the 10.10 SDK that would bind it into the 10.4-floor i386 slice. It now follows the deployment target; the txtRecord type still follows the SDK. PowerPC and arm64 compiles are unaffected.
A floor check of every undefined symbol against the 10.4u SDK (i386) and a real 10.6.8 system (x86_64) passes. 2.16.2 ships the 2.16.1 PowerPC and arm64 slices byte for byte and new i386 and x86_64 slices only. The in-DMG README now says the app is notarised.

## 2026-12-01 `Fix Launch Problems.command` removed from the DMG
Notarised apps find their data without the helper (Matt tested notarised builds on Apple Silicon), so it no longer ships. Removed `scripts/bundle/Fix-Launch-Problems.command`, its copy in `scripts/make-dmg.sh`, and its steps, layout lines and troubleshooting section in the in-DMG README and `README.md`; `docs/RELEASE.md` no longer says the Classic-Mac DMGs keep it. `scripts/dmg-port.conf` keeps the name as an optional owned path so a deploy removes the stale helper from existing installs.

## 2026-11-30 Client ignored SIGTERM and SIGINT; only SIGHUP's default kill ended it
On the G5 Dual (Radeon 9600, Leopard) a fullscreen quake2 v2.15.1 ignored several SIGTERM and SIGINT over about four minutes, plus osascript quit attempts, and died only on SIGHUP, whose default action ends the process with no cleanup: as abrupt as a KILL for a process holding a fullscreen GL context, which can wedge these GPU drivers. The machine hard-hung minutes later (a separate signal storm from another game was the trigger; this death was a contributing hazard). The client `signalhandler.c` registered only crash handlers; the server copy already had upstream's deferred-quit `terminate`, and SDL_QUIT (the SDL 1.2 parachute's message) was never handled by `IN_GetEvent`.
Fix: SIGTERM, SIGINT and SIGHUP set `volatile sig_atomic_t quitnextframe` (misc.c) and nothing else; the unix main loop calls `Com_Quit()` before each `Qcommon_Frame`, so it fires in every state (finished timedemo, ERR_DROP console redraw), restores the display and writes the config; `SDL_QUIT` sets the same flag. Crash handlers unchanged. Test: `tests/test-sigterm-quit.sh`. Needs a real-hardware check and a new release.

## 2026-11-30 build.sh needed otool, so no Linux controller could build a PowerPC slice
The cpusubtype stamp check called `otool -h`, which only a Mac has; the Linux build container died with `otool: command not found` after the first slice compiled. It now reads the 12 header bytes (magic feedface, cputype 18, subtype) with dd and od, the same bytes macho-archs.sh reads. Found building the v2.16.0 candidate from the Linux controller.

## 2026-11-30 informational file(1) summaries guarded
build.sh and build-fat.sh printed `file` output under `set -euo pipefail`; a host without file(1) aborted the build after it had succeeded. Both calls run only when `command -v file` finds it (the slice check is lipo/macho-archs, not file).

## 2026-11-30 `smoke-quake2-intel-mini-lion` red: the host has no display, so exit 3 (NOT TESTED) read as a failure
Builds #7-#9 (September) were green because that job then ran the smoke on another Mac; #11 is the first real smoke of the Lion mini. The mini has no monitor: `Desktop is 800x600`, the production config asks for fullscreen 1024x768, SDL says `No video mode large enough`, the game exits within a second, and the shared smoke prints `VERDICT FAIL ... (process seen: no)`. `smoke_verdict` correctly turns that into exit 3 (NOT TESTED; the fanout counts it as SMOKE-SKIP). The single-host Jenkins job only maps exit 1 to UNSTABLE, so 3 shows red. Same log on the host since 2026-09-23.
Not a Quake2 regression and nothing in this repo to change but a test cell (`tests/test-scripts.sh`, smoke_verdict: 3 / 0 / 1 / 4). The fix is in old-mac-build-host `jenkins/rebuild.sh` (smoke job command): map exit 3 and 9 to exit 1 (UNSTABLE), or give the job `<unstableReturn>` for them. A display dummy plug on the mini would make it testable.

## #40 #53 #56 #57 #62 GCC14 -mcpu=970 -O2/-O3 register-allocation bug in five files
Real Tiger G5 crashes (EXC_BAD_ACCESS) in SDLMain.m (r27 reused as a zero literal: SIGBUS in main, #40), filesystem.c (FS_CreatePath strchr with r3 == 1, #53), clientserver.c (Com_Printf: `li r3,0` hoisted above Con_Print(msg), #56), files/pcx.c (LoadPCX drops the filename reload before FS_LoadFile, #57), common/cvar.c (Cvar_SetValue drops `mr r4,r29` before Cvar_Set, #62). `-S` diffs of -mcpu=970 against -mcpu=7400 show the missing register copy in each; the 7400 build is correct; -O0 removes it.
Fix: `scripts/ppc-cc-wrapper-gcc14.sh` compiles those five files at -O0 (init or print-bound, never benched); SDLMain.m also goes to the ObjC-capable compiler with the Apple runtime flags.

## #45 `build-fat.sh` lion leg shipped a v2.11.0 RC that segfaulted on real Lion
The x86-radeon580x fast path (#41) used Sequoia clang/ld64, which emits `LC_MAIN`; 2011 Lion's dyld only understands `LC_UNIXTHREAD`, a gap no compiler flag closes. Confirmed with `otool -l` and a direct exec on intel-gma950 (exit 139, zero stdout).
Fix: the lion leg builds on the pinned `BUILD_HOST` (real Xcode 4.6.x ld) by default; the x86-radeon580x path is opt-in (`QUAKE2_USE_IMAC2019_LION=1`) with a warning to verify `LC_UNIXTHREAD`.

## #47 A prior force-quit or crash hung the next launch forever
No window, no qconsole.log, no crash report. AppKit window-state restoration raised a modal `-[NSAlert runModal]` ("reopen windows?") via `-[NSPersistentUIManager promptToIgnorePersistentState]` before `applicationDidFinishLaunching:`; `sample` showed the main thread parked there. WatchLink ruled out (`+set watch_host ""` hung identically).
Fix: `NSQuitAlwaysKeepsWindows = false` in `Info.plist` (the real fix) plus `applicationSupportsSecureRestorableState:` returning `NO` in `SDLMain.m` (good practice, does not disable the prompt alone).

## 2026-09-23 Renderer init failure crashed the game (e7226281)
`VID_CheckChanges` fell back to `vid_ref gl`, the only renderer, so nothing reloaded and the next frame called through the freed renderer table: SIGSEGV in `SCR_UpdateScreen` plus a macOS crash alert (x86-radeon580x, forced scene-resolve failure, v2.13.0).
Now `Com_Error("Couldn't start the OpenGL renderer; see qconsole.log.")`. Same forced failure: exit status 1, no crash report.

## 2026-09-23 Fresh installs leaked the DMG mount on Panther (b57b242b)
Panther's hdiutil detaches only by device; `deploy-dmg.sh`'s fresh-install path detached by mount path, so 10.3 kept the image attached.
Now retries by path, forces, then detaches the whole-disk device, as `update-dmg.sh` already did (#77). Proved on the G3 under 10.3.9: path detach failed, the helper released the image. quake3 found the same bug.

## #85 Parallel DMG updates could silently skip a host (9a387c0a)
`update-dmg.sh` attached `dist/<dmg>` on the orchestration Mac to verify; concurrent attaches of one image race in hdiutil ("Resource busy", 1 in 12 with four parallel `--preflight`). In the v2.13.0 rollout that aborted a g5-tower-tiger update and the chained smoke tested the old install (caught by md5).
Fix: each run mounts a private APFS clone, byte-compared to the original first. 20 of 20 parallel preflights passed, no leftover mounts.
`update-dmg.sh controller` now installs locally and keeps hand-added `autoexec-controls.cfg` lines.

## #83 PowerPC Macs at Thousands of colors could not launch (cf3d518a)
The ppc member of the bundled SDL 1.2.15 framework quit ~2 s after launch with "Couldn't init SDL video: Unsupported display mode" at Thousands of colors (matthewdeaves/SDL#5 reproduced on the G3, 10.3.9).
Fix: replace only that member with release asset `retro/panther-ppc-sdl5-fix` (d298f453), sha256 `07cc046e…aac554401`, via `lipo -replace ppc` on a Lion mini. New ppc md5 `5f8cb597…` equals the asset.
i386/x86_64/arm64 members byte-identical; 10.3 floor and install name unchanged; engine not rebuilt.

## #69 Redundant framebuffer work on measured GPUs (dff140f3)
Radeon 9200 cleared depth and stencil separately: opt-in `gl_clear_combined` issues them together (same depth range, z-trick phases, polygon offset; recorded GL-call tests cover all 64 state combos). g4-radeon9200 demo1 1024x768 MSAA2 + projected shadows 40.60 to 55.70 fps (A/B/B/A), demo2 40.40 to 55.60.
Bloom restored the whole captured scene though its passes only touched the bottom-left corner: opt-in `gl_bloom_fastrestore` restores that corner for full views (original path kept for reduced/offset views).
GeForce 9400 demo1 1920x1080 bloom+MSAA2 about 42.7 to 49.9 fps, demo2 42.00 to 48.65. Captures match apart from small sampling differences; temporary renderer swaps, not the final DMG.

## 2026-09-22 Current Apple lipo omitted valid PowerPC slices (7e58b5fb)
The orchestration Mac's lipo reports thin PPC binaries as `big-endian-mach-o` and rejects PPC members of a valid fat binary, so the subtype check refused a correctly stamped G4 build.
Build and package checks now read numeric CPU type/subtype via otool (tests: six engine slices, generic PPC, malformed headers, tool failures; real G4 build passed all four subtype checks).
Native arm64 framework assembly uses LLVM lipo when Apple's cannot handle the PPC member; the arch list is verified via otool.

## 2026-09-22 Linux CI could not exercise occupied-install rollback (93ae99d7)
The installer fixture ran on Ubuntu but used Mac-only `md5`, `ditto` and BSD `stat` options. Helper now uses GNU equivalents on Linux, native Mac ops on the fleet; digest reads and device queries reject failed or malformed output.
Update and rollback fixtures pass on macOS and Linux. ShellCheck failure on comma-containing linker flags fixed by quoting array elements (compiler arguments unchanged).

## #33 Fixed-function bloom turned the Apple Silicon fullscreen image black (05abbc7f)
sdl12-compat renders the SDL 1.2 surface through an internal multisample framebuffer and wraps `glCopyTexSubImage2D`/`glReadPixels` to resolve it; QGL loaded those from OpenGL before SDL created the context, so bloom copied the unresolved framebuffer.
Fix: after `R_SetMode` creates the context, detect sdl12-compat by runtime symbol and replace both readbacks with `SDL_GL_GetProcAddress` addresses (real SDL 1.2 keeps its bindings).
Passed on Apple M5 and Panther G5/Radeon 9600; Radeon Pro 580X rendered with zero GL errors; GMA 950 untested (headless captures invalid). M5 bloom 264.55 fps warm median at 1920x1080 4x MSAA, so arm64 enables it with `gl_bloom_darken 1`; G3/G4 stay off on cost.
Evidence: `benchmarks/experiments/2026-09-12-bloom-readback/`.

## #67 Occupied installs had no rollback-safe update path (8096356b)
The fresh deployer refused an existing `/Applications/Quake2`, leaving no bounded way to install a validated successor.
`deploy-dmg.sh --update` preflights the exact DMG, copies the whole install to a same-volume stage, verifies preserved data and runtime, and promotes only after all pre-publish gates pass; success keeps the old install under a unique rollback name.
A failed post-publish gate restores the original path and keeps the rejected candidate. Fixtures cover refusal, automatic restore, update and explicit restore.

## #33 DMG with an arm64 executable shipped without SDL2, then pruned the last tested candidate (c96a9875)
A config-only package took the six-slice executable from a tested DMG but omitted `libSDL2-2.0.0.dylib`; `make-dmg.sh` only warned, and after verification it pruned every older candidate (also breaks #67 rollback).
Missing SDL2 is now fatal whenever arm64 is present, and older candidates are kept for explicit post-acceptance cleanup. The rejected image stayed under `/private/tmp`, never deployed.

## #33 x86-radeon580x bloom cost -78% and drew nothing (422fb5e9)
demo1 1920x1080 real hardware: 530.6 to 115.35 fps with zero visible pixels. `r_bloom.c` overbright compensation (e9a30c3a) divides the clamped 8-bit value by `gl_overbrightbits` before the `v0^(darken+1)` self-multiply, so at `gl_overbrightbits 4`, darken 4 a saturated pixel is `(0.25)^5`, 32x dimmer than g5-radeon9600-tower's `(0.5)^5`. ImageMagick RMSE off-vs-on 0.0000-0.0003 (noise floor).
Fix: `gl_bloom_darken 1` in `autoexec-x86-radeon580x.cfg`: RMSE 0.018-0.044, same cost (115.35 vs 115.20 fps), since the fullscreen capture/composite is the cost, not the darken passes. g5-radeon9600-tower `darken 4` untouched.

## #56 x86-radeon580x g5 build: `Com_Printf` called `Con_Print(NULL)`, SIGSEGV in `S_Init` (7f629de1)
`-S` diff, `-mcpu=970` vs `-mcpu=7400`, GCC14: at `-O2/-O3` 970 hoists `li r3,0` (setup for a later `Sys_ConsoleOutput(NULL)`) above the branch that falls through to `Con_Print(msg)`, so it runs with `r3 == 0`; 7400 keeps `msg` in a callee-saved register. Third file hit by this GCC14 register-allocation class (`filesystem.c` #53, `SDLMain.m`).
Fix: `clientserver.c` added to `ppc-cc-wrapper-gcc14.sh`'s per-file `-O0` list. A real Tiger G5: crash gone, engine reaches `VID_LoadRefresh`/`ref_gl.so`, then a different crash (split to a new issue).

## #55 IP bans did not survive a server restart (396dcf26)
`sv addip`/`sv writeip` write `listip.cfg` (`game/g_svcmds.c`) but nothing execs it on startup; same shape as old-mac-half-life-1#31.
Fix: `server.cfg` execs `listip.cfg` unconditionally (a harmless "couldn't exec" before the file exists, per `Cmd_Exec_f`). Documented in `server/README.md`.

## #44 `getaddrinfo()` on the main thread blocked first launch on Wi-Fi (671db998)
x86-radeon580x: app runs, no window, ignores SIGTERM. `SV_InitGame` (`sv_init.c:388`) resolves the dead id master IP on every server start (including the attract-loop server), and `NET_StringToSockaddr` (`network.c:411`) called plain `getaddrinfo()` even for a literal IP, which can block indefinitely on Wi-Fi with an unreachable target.
Fix: try `AI_NUMERICHOST` first (never touches the network), real lookup only for a hostname. Hits any Wi-Fi fleet machine.

## #44 Manual drag-and-drop installs never cleared quarantine (2bb6d8d9)
Unlike the `deploy-dmg.sh` SSH path, a Safari-downloaded install never ran the quarantine-clearing step. `scripts/make-dmg.sh` now ships `Fix and Install.command` in the DMG, which runs `clear-launch-quarantine.sh` before first launch.

## #43 `deploy.sh` had no `TARGET` case for the five G5-tower aliases (2026-08-29, 0b5456af)
`g5-tower-panther`/`g5-tower-tiger`/`g5-tower-leopard`/`g5q-tiger`/`g5q-leopard` never got game data: launch "opens then quits", `baseq2/` held only `game.so`. `deploy-dmg.sh` only preserves existing data and the aliases (added build-host#30) were never wired into `deploy.sh`; not the engine or the #42 floor fix.
Added the five TARGET cases. Verified on g5-tower-panther (10.3.9): real GL render, full demo, then a fullscreen bench point (153.8 fps at 1680x1050, desktop-capture, R300-safe).

## #35 Double-click launch spun at 100% CPU on Intel, no window (c1cefca1)
x86-radeon580x, intel-gma950, intel-gma950-b. SDLMain.m chdirs to the bundle parent only when `gFinderLaunch` is set, which SDL 1.2 sets only for a `-psn` argv that LaunchServices stopped passing ~10.9. So `dlopen("./ref_gl.so")` in `VID_LoadRefresh` failed silently and every renderer export stayed NULL.
Cause: the arm64-only `OSX_ChdirToBundleParent()` guard was never extended to x86_64/i386. Fix in `yquake2/src/backends/unix/main.c`. PowerPC unaffected (Panther/Tiger still pass `-psn`; 10.3/10.4 SDKs cannot compile `_NSGetExecutablePath`).
intel-gma950-sl "cannot create an OpenGL pixel format" (#29) was this same bug (NULL renderer table before pixel-format creation), fixed by the same commit.

## #35 Release DMG `ditto` copy preserved `com.apple.quarantine` (07bdd420)
The browser-downloaded DMG's quarantine flag was preserved into the installed bundle, so Gatekeeper blocked or warned on double-click (also #34).
Fix: `scripts/clear-launch-quarantine.sh` (canonical from `old-mac-build-host`) strips it and force-re-registers with `lsregister`, run in `deploy-dmg.sh`'s remote install right after the byte-verified copy.

## #37 g5q-tiger could not deploy: `hdiutil attach` fails `0xE00002C9` (892d34e2)
Kext-layer fault on that machine for every DMG (diagnosed at `old-mac-build-host#41`; survives reboot and power cycle).
`deploy-dmg.sh` now falls back to mounting on a working host and rsyncing the extracted contents, triggered only on that hdiutil exit path (every other host unchanged).

## #38 `smoke-dmg.sh` deleted `qconsole.log` before each launch (34ce29d4)
A run that crashed before the engine flushed its log left nothing for the final `scp` ("no qconsole.log") and no prior transcript. Found first in halflife's identical bug (ADR 0018).
Fix: rotate to `qconsole.prev.log` instead of deleting.

## #28 `deploy-dmg.sh` never cleared a stale `baseq2/autoexec.cfg` (45ca55f0)
Unlike `deploy.sh`, a machine that once autoexec'd a debug/bench cfg kept re-applying it after every fresh DMG install ("launches but wrong", no code change). Folded into #35's launch-reliability sweep.
Fix: clear it in the remote install step, matching `deploy.sh`.

## #33 Bloom rendered into the `R_LoadPic`/`it_pic` 2D pic cache (d85a6281)
The UI pic-cache target is the wrong texture path for a full-screen post-process (right only by accident).
Fix: dedicated `qglTexImage2D` render targets for bloom. Bloom stays off on weak GPUs (GMA950 measured -43%): a tier decision, not this bug.

## #23 Build-host lock released on process identity alone (12997f86)
A sibling session's build could drop another session's live claim on the same Intel mini.
Fix: claim with a nonce (`build-fat.sh`/`build.sh`/`pick-build-host.sh`) so a release only succeeds against the claim that made it.

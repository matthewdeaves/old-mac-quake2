# v2.12.0 release evidence, 2026-09-22

## Artifact

- `dist/Quake2-OldMac-v2.12.0.dmg`, SHA256
  `e2cd2fd1342a13a8ec77af4178601073d9834c9f2f05314cda598dd3487d2031`.
  Packaged on g4-radeon9200 (Tiger), `logs/package.log`.
- Built from engine source `c04ad992` (source stamp
  `92213e21568bda62b2f7acca69065c789607d85c96d5b6598cc142b7929ab6ff`).
  Commits after it up to the tag change only scripts and evidence, not
  engine source.
- Bundle version `5.11-oldmac-v2.12.0`. Six slices on each of `quake2`,
  `ref_gl.so` and `baseq2/game.so` (numeric `otool -h`, `scripts/macho-archs.sh`):
  `ppc750 ppc7400 ppc970 x86_64 i386 arm64`.
- MD5 inside the image, ad-hoc signed: `quake2` `2f7874ddbd9f78498d35dce1b107aa38`,
  `ref_gl.so` `b048e080987ec664bb6ae23831ed4ee7`, `game.so`
  `fec331f2a3c42cdcaed3c20a0c7c115f`, `q2ded` `5624f403ec42c49cbab95d945db7add7`.

## Install and smoke

Each host was upgraded in place from the image by `update-install-tree.sh`,
keeping a named rollback under `~/oldmac/quake2/rollbacks/`. After install,
each host read back engine MD5 `2f7874dd…` and version `5.11-oldmac-v2.12.0`.
Smokes use the production config, sound disabled, system output muted.

| Host | OS | GPU | Slice | Smoke | Result |
| --- | --- | --- | --- | --- | --- |
| g3-rage128 | 10.3.9 Panther | ATI Rage 128 | ppc750 | Jenkins `smoke-quake2-g3` #5 | PASS, new game started (no argv on this OS, #35) |
| g4-radeon9200 | 10.4.11 Tiger | ATI Radeon 9200 | ppc7400 | Jenkins `smoke-quake2-g4-radeon9200` #3 | PASS, new game started (#35) |
| g5-radeon9600-imac | 10.5.8 Leopard | ATI Radeon 9600 | ppc970 | Jenkins `smoke-quake2-g5-radeon9600-imac` #5 | PASS, native 1440x900, new game started (#35) |
| intel-gma950-sl | 10.6.8 Snow Leopard | NVIDIA GeForce 9400 | x86_64 | Jenkins `smoke-quake2-intel-gma950-sl` #4 | PASS, demo1 29.8 fps, vsync on |
| x86-radeon580x | 15.7.9 Sequoia | AMD Radeon Pro 580X | x86_64 | Jenkins `smoke-quake2-intel-gma950` #7 (FLEET_HOST x86-radeon580x), 2026-09-22 ~20:14 BST | PASS, demo1 73.5 fps, vsync on, 1920x1080 desktop fullscreen, bloom 1, MSAA 8. Console checked unlocked first (`gui-precondition.sh`: ready). #5 is void, see below |
| controller | 26.6.2 | Apple M5 | arm64 | `scripts/smoke-dmg.sh controller` | PASS, demo1 59.4 fps, vsync on |

Smoke fps is a vsync-on production launch, not a benchmark.

Two smokes that failed before the game launched were re-run, and neither is
counted: x86-radeon580x #4 (a Jenkins git fetch raced a concurrent job on the same
agent checkout) and g5-radeon9600-imac #4 (the picker reported the host briefly busy).

The controller has no remote `--update` path in `deploy-dmg.sh`, which tried
to SSH to a host named `controller` and refused before changing anything.
It was installed with the same `update-install-tree.sh` primitive run
locally under a `pick-bench-host.sh --run controller` claim,
`logs/deploy-controller.log`. Afterwards, the user's local M5 sound-on lines
were re-appended to the bundled `autoexec-controls.cfg`, and the second smoke
passed with them in place.

## Correction, 2026-09-22 19:45: the x86-radeon580x smoke is untested, not a pass

x86-radeon580x's console locked when its display slept at 17:52 and stayed locked
until 19:35 (old-mac-build-host#88, from its pmset and unified logs). Smoke #5
finished at 18:01, inside that window: WindowServer logged the quake2
fullscreen capture into the locked session at 18:00:53. The engine rendered
the timedemo, but nothing could have been on screen, so the precondition of
a visible, unlocked display failed. **The required x86-radeon580x release smoke is
therefore still outstanding for v2.12.0.** A re-run at 19:39, after checking
`CGSSessionScreenIsLocked` was absent, did not start: buildhost held the host
for the #88 fix. The engine on x86-radeon580x is still the release binary
(`2f7874dd…`).

**Re-run, 2026-09-22 ~20:14 BST: PASS.** Jenkins `smoke-quake2-intel-gma950` #7,
FLEET_HOST x86-radeon580x. The job's own `gui-precondition.sh` step reported the
console ready (not locked, display power 4) before launch. Engine md5 was
`2f7874dd…`, the release binary. It rendered demo1 to completion at 73.5 fps,
vsync on, with live read-back `gl_bloom 1`, `gl_msaa_samples 8`, 1920x1080,
`vid_desktopfullscreen 1` and `gl_swapinterval 1`.
`logs/smoke-x86-radeon580x-recheck.log`. This closes the required x86-radeon580x
release smoke.

## Not covered


- g3-rage128-tiger (G3 on Tiger): not booted, since only one partition runs at a time.
- intel-gma950 (GMA 950, Lion): off. intel-gma950-b was building for another repo.
- g4-geforce2mx, g4-radeon9000 and the G5 towers: off.
- i386: never tested on hardware (unchanged).

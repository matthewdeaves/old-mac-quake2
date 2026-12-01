# scripts/

Index only. How to use them: `docs/BUILD.md` and `docs/BENCH.md`. Why they work
the way they do: `docs/adr/`.

| Script | Role |
|---|---|
| `shared.sh <name>.sh` / `pick-bench-host.sh` | run the pinned shared script (`pick-build-host.sh` etc.) from old-mac-build-host; `pick-bench-host.sh` is a path-stable stub |
| `build.sh <g3\|g4\|g5\|lion>` | one slice. Wipes its output dir, `make clean`s remotely, then **asserts and re-stamps the cpusubtype**. ADR 0001, ADR 0006 |
| `build-fat.sh` | g3→g4→g5→lion sequentially on ONE pinned host, then `lipo`. The only supported way to produce `build/q2-fat` (`Q2_FUSE_ONLY=1` reuses the five built trees to fuse a late arm64 slice) |
| `deploy.sh <machine>` | dev install: ships the fat `Quake2.app` plus the loose `ref_gl.so` / `q2ded` / `baseq2/game.so`; md5-verifies what landed. Releases go through the DMG scripts below |
| `stage-common.sh`, `ssh-opts.sh` | sourced by those and the other scripts: the one staging layout (`deploy.sh` and `make-dmg.sh` share it) and the one ssh option list |
| `make-dmg.sh` | stages the image, runs `hdiutil create -format UDZO -fs HFS+ -layout SPUD` on a **Tiger** box, then mounts the result and md5s every binary inside it against source. ADR 0005, ADR 0006 |
| `deploy-dmg.sh <machine> [version]` | installs or updates from the image, replacing only the runtime and md5-verifying it; no rollback kept. Thin stub that runs the shared script from old-mac-build-host (#96) via `shared.sh`; Quake II's settings are `dmg-port.conf` and `dmg-hooks.sh` |
| `smoke-dmg.sh <machine>` | stub onto the shared script, like `deploy-dmg.sh`. Launches the installed copy with the PRODUCTION config and a timedemo so it auto-exits. ADR 0009 |
| `bench.sh <machine> <demo> <WxH> [runs]` | timedemo harness. Rejects a malformed resolution; refuses a non-native fullscreen on an rv351 host; TERM-sleep-KILL always |
| `parallel-bench.sh` | fleet grid over the aliases you pass (one per machine) |
| `join-smoke.sh <machine> <addr:port> [name]` | joins a live server from the installed client and holds the connection |
| `build-arm64.sh` | the arm64 slice, on an Apple Silicon Mac only (needs Xcode). Offline mode via `Q2_ARM64_VENDOR`, versions and hashes in `arm64-pins.sh` |
| `arm64-lease.sh bundle\|run` | arm64 on a leased macOS VM from the Linux controller: `bundle` stages source plus pinned tarballs, `run` ships it, builds under `/tmp`, fetches the slice, wipes the VM. `arm64-lease-vm.sh` is the half that runs there. `docs/BUILD.md`, Apple Silicon lease |
| `macho-archs.sh FILE` | path-stable shim onto the pinned shared `macho-archs.sh`: prints the Mach-O slice names from the header bytes (`ppc750 ppc7400 ... arm64`), no `otool` needed; unknown slices print `cpuN/M`. Callers run it as a command, never `source` it |
| `bench-adapter.sh` | port adapter for the shared bench-evidence contract; wraps `bench.sh` |
| `q2-launch.sh` | start/stop engines under supervision; never a bare `&` |
| `vm-frame-check.sh` | frame check against the QEMU Tiger VM. `docs/VM-TIGER.md` |
| `screenshot.sh` | visual A/B captures; same rv351 safety rails as `bench.sh` |
| `ppc-cc-wrapper-gcc14.sh` | CC shim `build.sh` uses on a host with a GCC14 PPC toolchain (routes SDLMain.m to the Objective-C one) |
| `analyze.sh` | static-analysis pass over the engine tree |
| `build-server-linux.sh` | Linux `q2ded` + `game.so` in a Debian 11 container (`--arch x86_64\|aarch64`). ADR 0011 |
| `docker/server-build.Dockerfile` | that container |
| `gen-decals.py` | generates every decal and shadow TGA. ADR 0012 |
| `watchlink-listen.py` | desktop receiver for the UDP player-state feed. `docs/WATCHLINK.md` |
| `bundle/` | static assets, the autoexec layer staged into the `.app`, and the DMG's README and launcher |

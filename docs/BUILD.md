# Build: deploy and package

Operational how-to for building the six-slice fat `Quake2.app`, deploying it and packaging the DMG. Builds and CI run on `old-mac-build-host`; this repo's scripts are thin callers plus the shared-script pin.
Reasoning lives in the ADRs, not here: slices and cpusubtype stamping **ADR 0001**, engine pin **0002**, SDL **0004**, build hosts and DMG host **0005**, verification **0006**.
Sections: Commands, Hosts and mirror, Build targets and flags, Tiger and Panther patch class, Deploy layout, Shared scripts, DMG install, Game data, QuakeSpasm reuse.

## Commands

```sh
scripts/shared.sh pick-build-host.sh --status    # which mini is free
scripts/build.sh <g3|g4|g5|lion>                 # one slice, claims a host, flocks
scripts/build-fat.sh                             # g3→g4→g5→lion + lipo; pinned host; x86-radeon580x lion leg opt-in (below)
scripts/deploy.sh <machine>                      # ships build/q2-fat over ssh
scripts/make-dmg.sh                              # → dist/Quake2-OldMac-<ver>.dmg, on a Tiger box
scripts/deploy-dmg.sh <machine>                  # install from the mounted image, as a human does
scripts/smoke-dmg.sh <machine>                   # launch the installed copy with the PRODUCTION config
scripts/bench.sh <machine> <demo> <WxH> [runs]   # see docs/BENCH.md
```

`BUILD_HOST=<alias>` pins a mini. `DMG_HOST=<alias>` is required: the packaging box, a free Tiger G4 (`scripts/shared.sh fleet-hosts.sh --os <alias>` tells you what an alias boots).

## Hosts and mirror

The remote source mirror is `~/oldmac/quake2/`. `rsync --delete` is scoped to that child only. The latest per-target compiler logs live in its `logs/` child, and `build-fat.sh` uses its `fat-stage/` child for lipo input and output.

`build-fat.sh`'s g3/g4/g5/**and x86_64 (`lion`)** legs and the final lipo all stay on the one pinned `BUILD_HOST` by default. `x86-radeon580x`'s Sequoia `ld64` emits `LC_MAIN` where real Lion's 2011 dyld needs `LC_UNIXTHREAD`, a linker-generation gap no compiler flag closes, so a `lion` leg built there segfaults instantly on real Lion (BUGFIXES #45, shipped in a v2.11.0 RC). There is no opt-out: the x86_64 leg always builds on a real Lion host.

**Never run two PPC builds on the same mini at once** (ADR 0005). Two builds on different minis are fine.

## Build targets and flags

Chip family plus SDK, not machine identity. Full table with reasoning in ADR 0001.

- `g3` → g3-rage128. `-arch ppc -isysroot /Developer/SDKs/MacOSX10.3.9.sdk
  -mmacosx-version-min=10.3 -mcpu=750 -O3`
- `g4` → g4-geforce2mx, g4-radeon9000, g4-radeon9200. Same SDK and min-OS, plus
  `-mcpu=7400 -faltivec -maltivec -mabi=altivec -mtune=7450 -O3
  -isystem /usr/lib/gcc/powerpc-apple-darwin10/4.0.1/include`
- `g5` → g5-radeon9600-imac. `-isysroot /Developer/SDKs/MacOSX10.5.sdk
  -mmacosx-version-min=10.5 -mcpu=970 -maltivec -mabi=altivec -O3
  -DQ2_ARCH_PPC970`
- `lion` → intel-gma950, x86-radeon580x. `-arch x86_64 -mmacosx-version-min=10.6 -O3`

All of these ride into the build through `OSX_ARCH=`, because yquake2's Makefile references rather than assigns it (`CFLAGS += $(OSX_ARCH)`, `LDFLAGS := $(OSX_ARCH) -lm`, and the `SDLMain.m` Objective-C rule), so `-isysroot`, `-mmacosx-version-min`, `-arch`, `-mcpu` and `-O3` all travel together. `-Wl,-w` suppresses the 10.3.9 SDK's crt1.o "-mlong-branch no longer needed" warnings.

Makefile knobs `scripts/build.sh` overrides: `WITH_CDA=no`, `WITH_OGG=no`, `WITH_OPENAL=no`, `WITH_SYSTEMWIDE=no`; `WITH_RETEXTURING` and `WITH_ZIP` stay `yes`.

Four artifacts per slice: `quake2`, `q2ded`, `ref_gl.so`, `baseq2/game.so`.

## Tiger and Panther patch class

Patches applied to 5.11 (which targets 10.6+) so it builds against the old SDKs. Three landed as separate `patch:` commits in Phase A:

- gate `-rpath` on 10.5+ deployment targets (Makefile)
- link Darwin shared libraries with `-dynamiclib`, not `-shared` (Makefile)
- include `sys/types.h` before `sys/mman.h` on the Panther 10.3.9 SDK (`hunk.c`)

The class to expect if a new file is added: `NSAlertStyle` macros (10.4 only has `NSCriticalAlertStyle`), `stringWithCString:encoding:` (10.4+, needs a `stringWithCString:` fallback on 10.3), `kCGLCEMPEngine` (10.4.8+, absent from the 10.3.9 SDK headers, wrap in `#if MAC_OS_X_VERSION_MAX_ALLOWED >= 1040`), and Objective-C 2.0 dot notation, which gcc-4.0 does not parse. **Do not pre-patch speculatively**, let `make` surface the list.

## Deploy layout

See `docs/DEPLOY.md`.

## Shared scripts

See `docs/DEPLOY.md`.

## DMG install

See `docs/DEPLOY.md`.

## Game data

See `docs/DEPLOY.md`.

## Reuse from QuakeSpasm

Do not duplicate: SSH config with legacy crypto and `~/.ssh/id_rsa_tiger`; the cross-build toolchain on the minis; the vendored prerequisites in `~/quakespasm/prereqs/` (Xcode 3.2.6, Xcode 2.5, SDL 1.2.15 sources, ~5 GB); `host-bin/qsreboot.sh`, already on every bench Mac and the reboot-recovery path for Q2 crashes too.

## Apple Silicon lease

The arm64 slice builds only on an Apple Silicon Mac with Xcode, a leased macOS VM that is wiped afterwards, builds only under `/tmp`, and may have no internet. From the Linux controller, with the five other slices already built from the same commit (the source stamp is content-addressed, so any non-excluded file changed since, docs included, forces them to rebuild):

```sh
scripts/arm64-lease.sh bundle   # any time: source export + pinned SDL2, sdl12-compat, cmake tarballs + manifest
scripts/arm64-lease.sh run      # during a lease only: ship, build offline, fetch the slice, wipe the VM (about 10 min)
cp -R "$ARM64_LEASE_DIR/arm64/release" build/arm64/ && Q2_FUSE_ONLY=1 scripts/build-fat.sh
SIGN_CMD="scripts/arm64-lease.sh sign" DMG_HOST=<a free Tiger G4> scripts/make-dmg.sh <version>   # still inside the lease: Linux has no codesign
```

Check the pickers for the build mini and the Tiger G4 before the lease opens: both steps after `run` happen inside the 60-minute window. `make-dmg.sh` can take `Q2_BUILD_DIR` (a verified fat directory) to package slices built from an earlier commit than the scripts running it, as long as `scripts/bundle/` and the engine are unchanged.

`ARM64_LEASE_DIR` is the work directory (default `build/arm64-lease`); `ARM64_VM_SSH` overrides the ssh words (default the lease tunnel on the loopback, port 2222). The VM build leaves `MacOSX/SDL.framework` as committed (`Q2_ARM64_SKIP_FUSE=1`): Apple's `lipo` cannot read the PowerPC members, so refresh the framework's arm64 member with a PowerPC-capable `lipo` only when the sdl12-compat tag in `scripts/arm64-pins.sh` moves.

## Source stamps

`scripts/source-stamp.sh` is canonical in buildhost. Port-specific exclusions belong in `scripts/source-stamp-excludes.sh`; the shared helper takes that list as an argument. 

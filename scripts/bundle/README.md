# scripts/bundle/

Static assets staged into `Quake2.app` by `scripts/deploy.sh` and
`scripts/make-dmg.sh`.

The layering model, the call-site constraint, the machine map and the
comment-stripping rule are all in **ADR 0007**. Cvar meanings and per-machine
values are in `docs/CONFIG.md`.

| File | Role |
|---|---|
| `Info.plist` | CFBundle metadata. Read by Panther, Tiger, Leopard, Lion and modern Finder for icon and bundle recognition. `deploy.sh` / `make-dmg.sh` stamp the version from `git describe` |
| `autoexec-controls.cfg` | layer 0: shared WASD + mouse-look, overriding stock yquake2's ESDF layout |
| `autoexec-ppc750/ppc7400/ppc970/x86_64.cfg` | layer 1: per-arch baseline, selected at **compile** time. The floor that makes any G3/G4/G5/Intel Mac playable, not just the bench boxes |
| `autoexec-<class>.cfg` | layer 2: per-machine overlay, named by CPU and GPU class (`g3-rage128`, `g4-geforce2mx`, `g4-radeon9000`, `g4-radeon9200`, `g4-imac`, `g5-radeon9600-imac`, `g5-radeon9600-tower`, `intel-gma950`, `x86-radeon580x`), selected at **runtime** by `hw.model` through the map in `yquake2/src/common/misc.c`. Several models can share one class |
| `autoexec-arm64.cfg`, `autoexec-i386.cfg` | layer 1 baselines for the Apple Silicon and 32-bit Intel slices, selected at compile time |
| `autoexec-gpu-r300-g5.cfg` | layer 2b: GPU tier for a G5 whose `hw.model` matched no overlay but whose display is an R300/R420 Radeon with 128 MB or more |

## Design intent per class

Read the header comment in each cfg for the full context. The short version:

| Class | Intent |
|---|---|
| `g3-rage128` | strip everything the Rage 128 cannot do cheaply, then spend the reclaimed budget on the ULTIMATE texture/filter/shadow/fog stack (ADR 0010) |
| `g4-geforce2mx` | the Rage 128 class's austerity with 32 MB VRAM; dlights off, billboard halos instead |
| `g4-radeon9000` | middle of the fleet, GPU-light and CPU-bound, quality up |
| `g4-radeon9200` | fastest PPC; the Radeon 9000 stack with a higher maxfps |
| `g5-radeon9600-imac` | most-capable PPC tune at native desktop size. **Also a safety entry**, the overlay's `vid_desktopfullscreen` is what stops the baseline's 1024x768 becoming a mode switch the R300 cannot survive (ADR 0008) |
| `g5-radeon9600-tower` | the dual-G5 tower: R300 at its native size, flashblend off, bloom on |
| `g4-imac` | **untested, no such machine here.** Built on the GeForce2 MX floor, pinned at 1024x768 |
| `intel-gma950` | treat the GMA 950 as a slightly better R9200; never `glFinish`, the Apple driver hates it |
| `x86-radeon580x` | Polaris with 8 GB, max every 5.11-era knob; new cherry-picks land here first |

## Adding a machine

1. Add the machine's host entry to the fleet table in `old-mac-build-host` (`jenkins/fleet.tsv`) so `deploy.sh <alias>` resolves it.
2. If its CPU and GPU match an existing class, only add its `hw.model` string to the map in `yquake2/src/common/misc.c` (and to the mirror map in `yquake2/src/backends/sdl_osx/SDLMain.m`).
3. Otherwise create `autoexec-<cpu>-<gpu>.cfg` from the closest class, declare `set q2_overlay_gpu`, and map it the same way.
4. Run `scripts/deploy.sh <alias>`; the staging step picks the file up.
5. Bench it before setting any default (ADR 0010).

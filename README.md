# Quake II: old-Mac port

[Quake II](https://github.com/yquake2/yquake2) (yquake2 5.11) as one `Quake2.app` for PowerPC, Intel and Apple Silicon Macs, from Mac OS X 10.3.9 Panther to current macOS. At start the app applies three config layers: shared controls, a per-CPU baseline, and a per-machine overlay chosen by `sysctl hw.model`. Every visual setting is a runtime cvar.

## Latest release

[Latest release](https://github.com/matthewdeaves/old-mac-quake2/releases/latest), disk image `Quake2-<version>-Classic-Mac.dmg`. One DMG covers every supported Mac.

From 2.16.1 the app is signed with a Developer ID and notarised by Apple, and the renderer (`ref_gl.so`), game library (`game.so`) and dedicated server (`q2ded`) are inside `Quake2.app`. Earlier releases are ad-hoc signed only.

## Supported Macs

One binary with six slices. The CPU alone selects the slice, so a Mac whose OS is older than its slice needs will not launch it.

| CPU | Slice | OS needed |
|---|---|---|
| G3 | `ppc750` | Mac OS X 10.3.9 or later |
| G4 | `ppc7400` | Mac OS X 10.3.9 or later |
| G5 | `ppc970` | Mac OS X 10.5 or later |
| Intel 32-bit (Core Solo / Duo) | `i386` | Mac OS X 10.4 or later |
| Intel 64-bit | `x86_64` | Mac OS X 10.6 or later |
| Apple Silicon | `arm64` | macOS 11 or later |

The 32-bit Intel slice has never been run on hardware. A G4 on Panther has not been run on hardware. Apple Silicon uses `sdl12-compat` over a bundled SDL 2.32.4; the other slices use SDL 1.2. The full support statement is in [`docs/SUPPORT.md`](docs/SUPPORT.md).

## Game data

Your own Quake II data goes in `Quake2/baseq2/` (lower case names):

- `pak0.pak` (required; the shareware one also works)
- `pak1.pak`, `pak2.pak` (3.20 patch)
- the `players/` folder from your retail `baseq2/` (without it player models are invisible in multiplayer)
- `video/` (optional)

No game data is in the DMG. Retail Quake II is sold on Steam and GOG.

## Install

1. Open the DMG and drag the `Quake2` folder to `/Applications`.
2. Put the game data in `Quake2/baseq2/`.
3. On macOS 10.12 or later, if the game cannot find its data or will not open, right-click `Fix Launch Problems.command` in the folder and choose Open, once. It clears the download quarantine flag on the whole folder. Not needed on 10.3.9 to 10.7. Fallback: System Settings > Privacy & Security > Open Anyway.
4. Double-click `Quake2.app`.

Keep the app and its game data in `/Applications`: on modern macOS an app it cannot identify is asked about access to Desktop, Documents or Downloads at every launch.

## Controls and fullscreen

| Action | Keys |
|---|---|
| Move | W A S D or arrow keys (left / right arrows strafe) |
| Look | mouse, not inverted |
| Fire | MOUSE1, CTRL |
| Jump / crouch | SPACE / C |
| Walk | SHIFT (run is on by default) |
| Weapons | 1-0, mouse wheel or `/` for next / previous |
| Inventory / use item | TAB / ENTER |
| Cycle items | `[` `]` |
| Chat / team chat | T / Y |
| Help computer | F1 |
| Menu | ESC |
| Quick save / load | F5 / F9 |
| Screenshot | F12 |

The game starts fullscreen at the desktop's current resolution, without a display mode switch. For a window, set `vid_fullscreen 0` (Options > Video). An Alt-Enter toggle has not been verified. The full list is in `CONTROLS.txt` in the DMG.

## Dedicated server

A headless Linux server builds from `yquake2-server/`; see [`server/README.md`](server/README.md).

## Build

See [`docs/BUILD.md`](docs/BUILD.md) and [`docs/RELEASE.md`](docs/RELEASE.md).

## License

GPL-2.0, see [`yquake2/LICENSE`](yquake2/LICENSE). Credit: id Software's Quake II engine and the [yquake2](https://github.com/yquake2/yquake2) project. Game data is not included.

Sister ports: [Quake](https://github.com/matthewdeaves/old-mac-quakespasm), [Quake III Arena](https://github.com/matthewdeaves/old-mac-quake3).

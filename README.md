# Quake II for old Macs

![Quake II on a Power Mac G5](docs/images/readme/quake2-g5.jpg)

Quake II for PowerPC, Intel and Apple Silicon Macs, from Mac OS X 10.3.9 Panther to today's macOS. It is one app built on [Yamagi Quake II](https://github.com/yquake2/yquake2), and it picks settings to suit the Mac it is running on.

## Download

**[Get the latest release](https://github.com/matthewdeaves/old-mac-quake2/releases/latest)** and pick `Quake2-<version>-Classic-Mac.dmg`.

The one disk image works on every Mac listed below. It is signed and notarised by Apple, so it opens normally on new Macs too.

## Which Macs

| Mac | System |
|---|---|
| PowerPC G3 and G4 | Mac OS X 10.3.9 or later |
| PowerPC G5 | Mac OS X 10.5 or later |
| 32-bit Intel (Core Solo, Core Duo) | Mac OS X 10.4 or later |
| 64-bit Intel | Mac OS X 10.6 or later |
| Apple Silicon (M1 and later) | macOS 11 or later |

What has been tested on real Macs is in [docs/SUPPORT.md](docs/SUPPORT.md).

## Install

1. Open the disk image and drag the `Quake2` folder to Applications.
2. Copy your Quake II data into the `baseq2` folder inside it. File names must be lower case.
   - `pak0.pak` is needed. The shareware one works too.
   - `pak1.pak` and `pak2.pak` come from the 3.20 patch.
   - The `players` folder from the full game is needed to see other players in multiplayer.
   - `video` is optional.
3. Open `Quake2.app`.

The game data is not included. Quake II is sold on Steam and GOG.

## Screenshots

<table>
<tr>
<td width="50%"><img src="docs/images/readme/quake2-1.jpg" alt="G4 with a Radeon 9000"><br>G4 with a Radeon 9000</td>
<td width="50%"><img src="docs/images/readme/quake2-3.jpg" alt="Intel Mac with GMA 950 graphics"><br>Intel Mac with GMA 950 graphics</td>
</tr>
<tr>
<td width="50%"><img src="docs/images/readme/quake2-2.jpg" alt="G4 with a Radeon 9000"><br>G4 with a Radeon 9000</td>
<td width="50%"><img src="docs/images/readme/quake2-4.jpg" alt="G4 with a Radeon 9200"><br>G4 with a Radeon 9200</td>
</tr>
<tr>
<td width="50%"><img src="docs/images/readme/quake2-5.jpg" alt="G4 with a Radeon 9000"><br>G4 with a Radeon 9000</td>
<td width="50%"><img src="docs/images/readme/quake2-6.jpg" alt="Intel Mac with GMA 950 graphics"><br>Intel Mac with GMA 950 graphics</td>
</tr>
<tr>
<td width="50%"><img src="docs/images/readme/quake2-8.jpg" alt="G4 with a Radeon 9200"><br>G4 with a Radeon 9200</td>
</tr>
</table>

## Controls

| Action | Keys |
|---|---|
| Move and strafe | W A S D or the arrow keys |
| Look | Mouse |
| Fire | Left mouse button, Ctrl |
| Jump, crouch | Space, C |
| Weapons | 1 to 0, mouse wheel |
| Inventory, use item | Tab, Enter |
| Quick save, quick load | F5, F9 |
| Menu | Esc |

The full list is in [docs/CONTROLS.md](docs/CONTROLS.md) and in the disk image.

The game starts full screen at your desktop's resolution. For a window, change it in Options > Video.

## Running a server

There is a Linux server too: see [server/README.md](server/README.md).

## Building it yourself

See [docs/BUILD.md](docs/BUILD.md) and [docs/RELEASE.md](docs/RELEASE.md).

## Licence and credits

GPL-2.0: see [yquake2/LICENSE](yquake2/LICENSE). Thanks to id Software and the [Yamagi Quake II](https://github.com/yquake2/yquake2) project.

## More games for old Macs

[Quake](https://github.com/matthewdeaves/old-mac-quakespasm), [Quake III Arena](https://github.com/matthewdeaves/old-mac-quake3), [Half-Life](https://github.com/matthewdeaves/old-mac-half-life-1), [Marathon](https://github.com/matthewdeaves/alephone)

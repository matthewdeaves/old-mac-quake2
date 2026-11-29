# Hardware targets and hazards

## Machines

| Machine | CPU | GPU | OS | Slice |
|---|---|---|---|---|
| **g3-rage128** PowerMac1,1 | 449 MHz PPC 750 | ATI Rage 128 16 MB | 10.3.9 Panther | `ppc750` |
| **g3-rage128-tiger** same Mac, 2nd partition | 449 MHz PPC 750 | ATI Rage 128 16 MB | 10.4.11 Tiger | `ppc750` |
| **g4-geforce2mx** PowerMac3,1 | 500 MHz PPC 7400 | NVIDIA GeForce2 MX 32 MB | 10.4.11 Tiger | `ppc7400` |
| **g4-radeon9000** PowerMac3,5 | 733 MHz PPC 7450 | ATI Radeon 9000 Pro 64 MB | 10.4.11 Tiger | `ppc7400` |
| **g4-radeon9200** PowerMac10,1 | 1.25 GHz PPC 7447A | ATI Radeon 9200 32 MB | 10.4.11 Tiger | `ppc7400` |
| **g5-radeon9600-imac** PowerMac8,2 | 2.0 GHz PPC 970FX | ATI Radeon 9600 128 MB | 10.5.8 Leopard, 1440x900 | `ppc970` |
| **intel-gma950** Macmini2,1 | 2.33 GHz Core 2 Duo | Intel GMA 950 64 MB | 10.7.5 Lion | `x86_64` |
| **x86-radeon580x** iMac19,1 | 3.7 GHz i5-9600K | AMD Radeon Pro 580X 8 GB | 15.7 Sequoia | `x86_64` |

Build minis: `intel-gma950` and `intel-gma950-b` (Macmini2,1, 10.7.5, identical toolchain).

`g3-rage128`/`g3-rage128-tiger` are one machine, two OS partitions, one booted at a time. Use buildhost’s canonical `scripts/boot-target.sh <target-alias> "why"`, then acquire the target normally; procedure: `../old-mac-build-host/docs/multi-boot-switching.md`. Check the sibling boot before declaring the Mac down. Pass `parallel-bench.sh` one alias per machine.

**iMac G5 hazard**: the Radeon 9600 Leopard driver hard-hangs the whole OS on a non-native fullscreen mode SWITCH (grey screen, no SSH, power button only). Guards: `vid_desktopfullscreen`, `GLimp_ForceDesktopFullscreen()`, `bench.sh` refusing. Never bypass them or trigger a remote non-native switch. ADR 0008

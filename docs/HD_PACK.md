# HD texture pack: install guide

How to install an HD texture pack (TGA/JPG replacements for the pak0 textures), which machines should run it, and how to verify and measure it. No pack ships in this repo; why, and how the bundle search path is wired: **ADR 0012**.
Sections: How retexturing loads, Two install paths, Per-machine on/off, Candidate packs, Verifying and measuring, Not implemented.

## How retexturing loads

With `WITH_RETEXTURING=yes` (compiled into every slice since `3b594e1`) the
engine looks for TGA/JPG replacements for every `.pcx` / `.wal` it loads from
`baseq2/pak0.pak`. Search order follows the order game directories were added to
the filesystem chain (`FS_AddGameDirectory`, newest first). A miss falls back
transparently to the original 256x256 asset.

## Two install paths

**1. Next to the paks** (per-user, mix and match):

```
/Applications/Quake2/
  Quake2.app/
  baseq2/
    pak0.pak  pak1.pak  pak2.pak
    textures/e1u1/wall1_1.tga …
    players/male/grunt.tga …
```

**2. Inside the bundle** (self-contained `.app`):

```
Quake2.app/Contents/Resources/hd-pak/
  textures/e1u1/wall1_1.tga …
  players/male/grunt.tga …
  decals/bullet.tga  blood.tga  greenblood.tga  scorch.tga …
```

The `hd-pak/` directory is added to the search chain **directly**, with no
`/baseq2` suffix, so files sit at `hd-pak/<gamerel>`, matching
`R_FindImage("textures/e1u1/wall1_1.tga")` and
`R_FindImage("decals/bullet.tga")`.

To stage a pack this way: drop the source into `scripts/bundle/hd-pak/` (a
directory you create; not checked in), have `scripts/deploy.sh` `cp -r` it into
`$APP/Contents/Resources/` next to the cfg copies, then rebuild fat and
redeploy. Cost: 200-500 MB of `.app` size and a slower deploy rsync.

## Per-machine on/off

| Machine | `gl_retexturing` | VRAM | Note |
|---|---|---|---|
| g3-rage128 (R128 16 MB) | 0 | tight | cannot afford full-res replacements |
| g4-geforce2mx (GF2 MX 32 MB) | 0 | tight | would fit a subset, but CPU TGA decode on a 500 MHz G4 dominates map load |
| g4-radeon9000 (R9000 64 MB) | 1 | comfortable | first HD experiment candidate |
| g4-radeon9200 (R9200 32 MB) | 1 | viable | tight, works for moderate packs |
| intel-gma950 (GMA 950 64 MB) | 1 | comfortable | Intel driver handles TGA/JPG fine |
| x86-radeon580x (Polaris 8 GB) | 1 | unbounded | even 4K upscales fit |

## Candidate packs

None are bundled; sourcing is the operator's.

| Pack | Licence | Notes |
|---|---|---|
| NeuralUpscale 2x | derivative, id1 EULA | ~400 MB, community AI upscale. Most accessible; natural, no reinterpretation |
| Berserker @ Quake2 HD | freeware | ~200 MB, heavily reworked with painted detail; more modernised than faithful |
| id1 retextured (Quaddicted) | per-asset, often CC | several smaller area-specific packs |
| Quake2-RTX assets | NVIDIA EULA, restricted | high quality but redistribution-limited; in practice only usable with NVIDIA's fork |

## Verifying and measuring

A clean retex load prints nothing, it is silent success. Set `developer 1` to
see `LoadJPG:` / `LoadTGA:` lines, or:

    grep -E "Loading retex|texture .* failed" ~/.yq2/baseq2/qconsole.log

A/B the cost:

    EXTRA='+set gl_retexturing 0 +gl_retexturing' scripts/bench.sh <machine> demo1 1024x768 3
    EXTRA='+set gl_retexturing 1 +gl_retexturing' scripts/bench.sh <machine> demo1 1024x768 3

Typical impact is **under 5% fps**: decode is a one-time per-texture cost paid
at map load, not per frame.

## Not implemented

Three engine knobs would help the tightest machines and none of them blocks
shipping a pack today: `gl_max_retex_size` to clamp uploaded texture dimensions
per machine; `gl_retex_mipmap_quality` to trade mip generation cost against
sample quality; and a palettised retexture mode that pre-quantises to 8-bit at
map load for the Rage 128.

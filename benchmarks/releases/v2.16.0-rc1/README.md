# v2.16.0-rc1 (PowerPC + Intel candidate) against v2.15.1

Interleaved A B A B A B, demo1, same Mac, installed from each image with deploy-dmg.sh before every leg, one bench-evidence run per leg (installed binary hash checked against the image's: all VALID). A = v2.15.1 release image, B = candidate (five slices, no arm64 yet). Sources of the candidate: slice stamp 2a71bdf37ffa.

| role | resolution | A fps (runs) | B fps (runs) | mean A | mean B |
|---|---|---|---|---|---|
| g4-radeon9200 (Tiger) | 1024x768 | 54.8 54.2 52.6 | 54.9 52.6 53.6 | 53.87 | 53.70 |
| intel-snow-leopard (GeForce 9400) | 1920x1080 | 48.0 46.2 45.4 | 48.0 46.5 46.4 | 46.53 | 46.97 |

No run for g3-rage128 (Panther) and intel-gma950/x86-radeon580x Lion minis: the hosts stayed claimed by other sessions for the whole window, and a G3 attempt was invalidated by another game starting on it. Both sides are within run-to-run noise (stdev about 1 fps) where measured: no regression.

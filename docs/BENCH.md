# Benchmarking and smoke testing

Operational surface for measuring fps and smoke-testing on the fleet. The rules (what a smoke test must be, banned methods, TERM-then-KILL, timedemo specifics, playability floors, the `res=1` integrity failure) are in **ADR 0009**: read it first.
Results land in `benchmarks/results.csv` (canonical, never wipe mid-round). Shared scripts are reached through `scripts/shared.sh` (see `docs/BUILD.md`, Shared scripts). Row-schema gaps: `docs/BENCH-PROVENANCE.md`.
Sections: Commands, Smoke test, Safety rails, Evidence bundles, Results.

## Commands

```sh
scripts/bench.sh <machine> <demo> <WxH> [runs]   # deterministic measurement
scripts/smoke-dmg.sh <machine>                   # production-config artifact test
scripts/parallel-bench.sh [--quick] <alias>...  # fleet grid; imac-style R300 leg: <alias>:1440x900
scripts/screenshot.sh <machine> …                # visual A/B
scripts/shared.sh bench-evidence.sh <machine> <round-label> [--requested k=v,...]  # one evidence bundle
scripts/shared.sh bench-compare.sh --baseline B... --candidate C...                # verdict from bundles
```

`pick-bench-host.sh` and `smoke-dmg.sh` are path-stable stubs onto the shared scripts: call them exactly as shown. Machines: `yosemite`, `yosemite-tiger`, `sawtooth`, `quicksilver`, `mini-g4`, `imac-g5`, `mini-intel`, `imac-2019`.

## Smoke test

`scripts/bench.sh <machine> demo1 <WxH> 1`, or `scripts/smoke-dmg.sh <machine>` for the shipped artifact. `bench.sh` runs `+set timedemo 1 +demomap demo1.dm2`, polls `qconsole.log` for the `frames … seconds … fps` line, then kills.

## Safety rails

Enforced by the scripts:

- **`imac-g5`**: `bench.sh` refuses fullscreen at any non-native resolution (`exit 3`) and defaults to a native same-mode capture. `G5_WINDOWED=1` gives safe windowed iteration. `parallel-bench.sh` takes the R300 leg as `<alias>:1440x900` (native panel res). **ADR 0008, never bypass this.**
- **`yosemite` / `yosemite-tiger`** are one machine on one IP with two OS partitions, only one booted at a time. Pass `parallel-bench.sh` one alias per machine; the bench lock refuses a non-booted partition. Switch with `ssh yosemite 'sudo bless --mount "/Volumes/<vol>" --setBoot'` then reboot with plain `sudo /sbin/reboot </dev/null`, **not** `sudo -n`, which Tiger's and Panther's sudo 1.6.x reject outright.
- Every run is TERM, sleep, KILL. Never a bare KILL.
- A malformed resolution is rejected rather than benched.

## Evidence bundles

`scripts/shared.sh bench-evidence.sh <machine> <round-label> [--requested k=v,...]` (build-host#104) drives ONE run through `scripts/bench-adapter.sh`, this port's own wrapper around `bench.sh`. It is passed via `BENCH_ADAPTER` because the fetched copy would otherwise look for it next to itself in the pin's read-only cache (the same gap alephone#43 found for `DMG_PORT_CONF`; the `deploy-dmg.sh`/`smoke-dmg.sh` shims work around their half internally). The bundle goes under `~/oldmac/evidence/quake2/<UTC-stamp>/` on the workstation: `meta.json`, `log.txt`, `stats.txt`/`stats.unit`, `effective.txt`, `requested.txt`, `verdict.txt` (`VALID` or `INVALID: <reasons>`). Exit 0 valid, 1 invalid, 2 usage/config. Full contract: `old-mac-build-host/docs/bench-evidence.md`.

Required env: `BENCH_ADAPTER="$REPO_ROOT/scripts/bench-adapter.sh"`; `BENCH_ARTEFACT=<local binary matching what is installed on the target>` (hashed on the workstation and compared against the installed binary: mismatch is INVALID, not "not checked"; PPC builds are not byte-reproducible, so use the exact deployed bits, e.g. extracted from the promoted DMG, not a fresh local build); `BENCH_RES=<WxH>` (forwarded to `bench.sh` and its imac-g5 native-mode guard); optionally `BENCH_DEMO` (default `demo1`).

The adapter is synchronous (`bench.sh` blocks until done), so the bundle's frame-capture and liveness checks are always "not checked", never a false VALID/INVALID: expected, not a gap (build-host#109).

Run several rounds back-to-back (a shell loop, one `bench-evidence.sh` per round) to separate cold-start effects or intermittent GPU variance from a real trend; the CSV path keeps only 3 run columns per invocation, so a 4+-round variance check belongs here.

`scripts/shared.sh bench-compare.sh --baseline <bundle...> --candidate <bundle...>` prints the verdict to quote (`BETTER`/`WORSE`/`INCONCLUSIVE`) from two or more bundles' `stats.txt`. It needs 2+ rounds per side for its cold-start discard to fire (build-host#114); a single round per side reads a confident verdict off pure noise.

## Results

`benchmarks/results.csv` is the canonical numeric record: one row per (commit, machine, demo, resolution) with three run columns and the median, plus the raw `qconsole.log` per run. **Never wipe it mid-round.** Three runs, median of runs 2 and 3.

Recovery for a wedged Mac: `ssh <machine> '~/bin/qsreboot.sh'`, then confirm it cycles.

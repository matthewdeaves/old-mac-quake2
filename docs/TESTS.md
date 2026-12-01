# Test entry points

## Local checks
`tests/gate.sh` runs all of the above plus `tests/test-standard.sh` (pin, `shared.sh` identity, `controls.tsv`, shims, no `--handoff`, DMG format); `scripts/push.sh` runs it before every push.

Run `tests/test-repo.sh` for repository contracts, `tests/test-macho-archs.sh` for the `scripts/macho-archs.sh` shim and its callers against printf-built Mach-O headers (fixture mode runs the vendored canonical copy in `tests/fixtures/macho-archs.sh`; with `OLDMAC_BUILDHOST_REPO` it runs the pinned one and checks the vendored copy is identical), `tests/test-scripts.sh` for the deploy, packaging, bench, join and launch scripts against fake ssh and tools (fixture mode with a stub `shared.sh` by default, which is what CI runs; set `OLDMAC_BUILDHOST_REPO` for the real shared scripts), `tests/test-sigterm-quit.sh` for the client TERM/INT/HUP deferred quit (source checks plus a host harness over the real `signalhandler.c`; needs gcc or docker), and `tests/test-renderer-refactor.sh` for renderer regressions.

## Runtime checks
Use `scripts/check-frames.sh <machine> [--update]` for deterministic image comparisons. The VM host-frame check is in `docs/VM-TIGER.md`; smoke and benchmark procedures are in `docs/BENCH.md`.

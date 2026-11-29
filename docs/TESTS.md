# Test entry points

## Local checks
Run `tests/test-repo.sh` for repository contracts, `tests/test-macho-archs.sh` for architecture inspection, `tests/test-scripts.sh` for the deploy, packaging, bench, join and launch scripts against fake ssh and tools (needs a sibling `old-mac-build-host`, exit 77 without; CI runs it when the `BUILDHOST_READ_TOKEN` secret exists), and `tests/test-renderer-refactor.sh` for renderer regressions.

## Runtime checks
Use `scripts/check-frames.sh <machine> [--update]` for deterministic image comparisons. The VM host-frame check is in `docs/VM-TIGER.md`; smoke and benchmark procedures are in `docs/BENCH.md`.

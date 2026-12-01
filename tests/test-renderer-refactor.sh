#!/usr/bin/env bash
# Production CPU algorithms and recorded GL calls; no window or fleet access.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/q2-renderer-tests.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
compiler="${CC:-cc}"
# Needs a C compiler with ASan/UBSan (local, else a gcc container); exit 77 (skip, not pass) without either.
if ! command -v "$compiler" >/dev/null 2>&1; then
  # No local compiler (u26 runs tools in containers): rerun inside one.
  if command -v docker >/dev/null 2>&1; then
    exec docker run --rm --init --network host -v "$repo_root":/src:ro -w /src ubuntu:24.04 bash -c \
      "apt-get update -qq && apt-get install -y -qq gcc libc6-dev libgl-dev >/dev/null && bash tests/test-renderer-refactor.sh"
  fi
  echo "NEEDS-CC: no C compiler ($compiler) and no docker; install gcc or set CC" >&2; exit 77
fi
case "$(uname -s)" in
  Darwin) linker=("-Wl,-dead_strip") ;;
  *) linker=("-Wl,--gc-sections" -lm) ;;
esac
"$compiler" -std=gnu99 "${RENDERER_TEST_OPT:--O2}" -g \
  -Wno-deprecated-declarations -ffunction-sections -fdata-sections \
  -fsanitize=address,undefined "$repo_root/tests/renderer-refactor.c" \
  "${linker[@]}" -o "$test_dir/renderer-refactor"
"$test_dir/renderer-refactor"
"$compiler" -std=gnu99 "${RENDERER_TEST_OPT:--O2}" -g \
  -Wno-deprecated-declarations -ffunction-sections -fdata-sections \
  -fsanitize=address,undefined "$repo_root/tests/renderer-clear.c" \
  "${linker[@]}" -o "$test_dir/renderer-clear"
"$test_dir/renderer-clear"
"$compiler" -std=gnu99 "${RENDERER_TEST_OPT:--O2}" -g \
  -Wno-deprecated-declarations -ffunction-sections -fdata-sections \
  -fsanitize=address,undefined "$repo_root/tests/renderer-bloom.c" \
  "${linker[@]}" -o "$test_dir/renderer-bloom"
"$test_dir/renderer-bloom"
"$compiler" -std=gnu99 "${RENDERER_TEST_OPT:--O2}" -g \
  -Wno-deprecated-declarations -ffunction-sections -fdata-sections \
  -fsanitize=address,undefined "$repo_root/tests/renderer-scene.c" \
  "${linker[@]}" -o "$test_dir/renderer-scene"
"$test_dir/renderer-scene"

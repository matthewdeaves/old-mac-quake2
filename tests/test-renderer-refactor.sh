#!/usr/bin/env bash
# Production CPU algorithms and recorded GL calls; no window or fleet access.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/q2-renderer-tests.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
compiler="${CC:-cc}"
# Needs a C compiler with ASan/UBSan; exit 77 (skip, distinct from pass) without one.
command -v "$compiler" >/dev/null 2>&1 || { echo "NEEDS-CC: no C compiler ($compiler); install gcc or set CC" >&2; exit 77; }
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

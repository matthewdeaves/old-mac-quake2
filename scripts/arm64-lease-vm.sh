#!/bin/sh
# Runs ON the leased VM, from the bundle root (shipped as vm-build.sh by
# scripts/arm64-lease.sh). Offline: every input is in ./vendor. Builds only
# under the directory it was unpacked in, which the caller wipes.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
Q2_ARM64_VENDOR="$HERE/vendor"
Q2_ARM64_PREFIX="$HERE/prefix"
Q2_SOURCE_STAMP_SH="$HERE/vendor/source-stamp.sh"
Q2_ARM64_SKIP_FUSE=1
export Q2_ARM64_VENDOR Q2_ARM64_PREFIX Q2_SOURCE_STAMP_SH Q2_ARM64_SKIP_FUSE
# A bundle made with ARM64_PREBUILT carries the finished SDL2 and shim: build the engine only.
if [ -d "$Q2_ARM64_VENDOR/prebuilt" ]; then Q2_ARM64_PREBUILT="$Q2_ARM64_VENDOR/prebuilt"; export Q2_ARM64_PREBUILT; fi

[ "$(uname -m)" = arm64 ] || { echo "vm-build: not an Apple Silicon Mac ($(uname -m))" >&2; exit 1; }
cd "$HERE/src"
scripts/build-arm64.sh

# The stamp build-arm64.sh wrote must be the one the bundle was exported at.
# shellcheck source=/dev/null
. "$Q2_SOURCE_STAMP_SH"
want="$(tr -d '[:space:]' < "$HERE/STAMP")"
got="$(source_stamp_read build/arm64/release)"
[ "$got" = "$want" ] || { echo "vm-build: stamp $got, bundle says $want" >&2; exit 1; }
echo "vm-build: OK (stamp $(echo "$want" | cut -c1-12))"

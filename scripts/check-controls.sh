#!/bin/sh
# Controls gate shim: the engine and docs live in old-mac-build-host (docs/controls-gate.md).
exec "$(dirname "$0")/shared.sh" check-controls.sh "$@"

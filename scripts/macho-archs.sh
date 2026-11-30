#!/bin/sh
# macho-archs.sh - path-stable shim for the pinned canonical script (shared-scripts.pin).
exec "$(cd "$(dirname "$0")" && pwd)/shared.sh" macho-archs.sh "$@"

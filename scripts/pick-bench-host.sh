#!/bin/sh
# pick-bench-host.sh - path-stable shim onto the pinned shared script; generated
# Jenkins jobs call it by this fixed path.
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SELF_DIR/shared.sh" pick-bench-host.sh "$@"

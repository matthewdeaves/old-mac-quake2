#!/bin/sh
# deploy-dmg.sh - path-stable shim. The pinned canonical script (shared-scripts.pin)
# finds this repo's scripts/dmg-port.conf and the newest dist/ DMG itself.
exec "$(cd "$(dirname "$0")" && pwd)/shared.sh" deploy-dmg.sh "$@"

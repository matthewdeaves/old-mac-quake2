#!/bin/sh
# deploy-dmg.sh - path-stable shim onto the pinned shared deploy-dmg.sh; resolves
# a bare version (or newest dist/*.dmg) to a full path and sets DMG_PORT_CONF.
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SELF_DIR/.." && pwd)"
DMG_PREFIX=; . "$SELF_DIR/dmg-port.conf"
# --update is a synonym the canonical script strips itself (host/version stay
# $1/$2 either way); strip it here too so this shim's own $1/$2 reading of
# host/version agrees with what it forwards on.
[ "${1:-}" = --update ] && shift
if [ -n "${2:-}" ]; then
	case "$2" in
		/*) DMG="$2" ;;
		*)  DMG="$REPO_ROOT/dist/${DMG_PREFIX}$2.dmg" ;;
	esac
else
	DMG="$(ls -t "$REPO_ROOT"/dist/"${DMG_PREFIX}"*.dmg 2>/dev/null | head -1)"
fi
[ -n "$DMG" ] && [ -f "$DMG" ] || { echo "deploy-dmg.sh: no DMG found (${2:-newest dist/*.dmg})" >&2; exit 2; }
exec env DMG_PORT_CONF="$SELF_DIR/dmg-port.conf" "$SELF_DIR/shared.sh" deploy-dmg.sh "$1" "$DMG"

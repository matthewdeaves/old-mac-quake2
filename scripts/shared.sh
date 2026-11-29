#!/bin/bash
# shared.sh - run a canonical old-mac-build-host script at THIS repo's pinned
# revision, from a read-only cache (ADR 0007).
#
# usage: scripts/shared.sh <script> [args...]       fetch at the pin and exec
#        scripts/shared.sh --resolve <script>       fetch, print the cached path
#                                                   (for sourced scripts: . "$(shared.sh --resolve x.sh)")
#        scripts/shared.sh --self-update            replace this file with the build-host checkout's copy
#
# The pin is shared-scripts.pin at this repo's root: a commit SHA or shared-vN
# tag in old-mac-build-host, found at $OLDMAC_BUILDHOST_REPO or ../old-mac-build-host.
# scripts/<script> is read with `git show <pin>:...` into $RETRO_SHARED_CACHE
# (default ~/.cache/retro-shared/<commit>/), content-addressed so a cached file
# is never rewritten. Any missing piece is fatal; there is no fallback copy.
#
# Exports for the script it runs: OLDMAC_BUILDHOST_REPO (the checkout it resolved,
# so a cached script can find jenkins/fleet.tsv), RETRO_SHARED_CALLER_REPO (this repo's name, for
# the pickers' lock owner) and RETRO_SHARED_WRAPPER (this file, so a shared
# script can --resolve a sibling shared script).
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF_PATH="$SELF/$(basename "${BASH_SOURCE[0]}")"
REPO_ROOT="$(cd "$SELF/.." && pwd)"
PIN_FILE="$REPO_ROOT/shared-scripts.pin"

usage() {
	echo "usage: $(basename "$0") [--resolve] <script> [args...]" >&2
	echo "       reads $PIN_FILE for the pinned revision" >&2
	echo "       --resolve <script>: fetch into cache, print the cached path, don't exec" >&2
	exit 2
}

BUILDHOST_REPO="${OLDMAC_BUILDHOST_REPO:-$REPO_ROOT/../old-mac-build-host}"
[ -d "$BUILDHOST_REPO/.git" ] || {
	echo "shared.sh: no old-mac-build-host checkout at $BUILDHOST_REPO" >&2
	echo "           set OLDMAC_BUILDHOST_REPO if it is not a sibling directory" >&2
	exit 1
}

if [ "${1:-}" = "--self-update" ]; then
	# temp + rename: bash reads this file incrementally, so never write it in place
	T="$(mktemp "$SELF_PATH.XXXXXX")" || exit 1
	cp "$BUILDHOST_REPO/scripts/shared.sh" "$T" && chmod +x "$T" && mv -f "$T" "$SELF_PATH" || { rm -f "$T"; exit 1; }
	echo "shared.sh: updated $SELF_PATH"
	exit 0
fi

RESOLVE_ONLY=0
if [ "${1:-}" = "--resolve" ]; then
	RESOLVE_ONLY=1
	shift
fi

SCRIPT="${1:-}"
[ -n "$SCRIPT" ] || usage
shift

case "$SCRIPT" in
*/*)
	echo "shared.sh: <script> must be a bare basename, not a path ($SCRIPT)" >&2
	exit 2
	;;
esac

if [ "$RESOLVE_ONLY" -eq 1 ] && [ "$#" -gt 0 ]; then
	echo "shared.sh: --resolve takes no script arguments ($*)" >&2
	exit 2
fi

[ -r "$PIN_FILE" ] || {
	echo "shared.sh: no pin file at $PIN_FILE" >&2
	echo "           create one: echo shared-v1 > shared-scripts.pin" >&2
	exit 1
}
PIN="$(tr -d '[:space:]' < "$PIN_FILE")"
[ -n "$PIN" ] || {
	echo "shared.sh: $PIN_FILE is empty" >&2
	exit 1
}

RESOLVED="$(git -C "$BUILDHOST_REPO" rev-parse --verify -q "${PIN}^{commit}" 2>/dev/null)" || {
	echo "shared.sh: pin '$PIN' does not resolve to a commit in $BUILDHOST_REPO" >&2
	exit 1
}

CACHE_ROOT="${RETRO_SHARED_CACHE:-$HOME/.cache/retro-shared}"
CACHE="$CACHE_ROOT/$RESOLVED"
DST="$CACHE/$SCRIPT"

if [ ! -r "$DST" ]; then
	mkdir -p "$CACHE" || exit 1
	# temp beside the destination, then rename: a concurrent first fetch of the
	# same pin never sees a half-written file, and a killed fetch leaves no temp
	TMP="$(mktemp "$CACHE/.fetch.XXXXXX")" || exit 1
	trap 'rm -f "$TMP"' EXIT
	trap 'exit 1' INT TERM
	if ! git -C "$BUILDHOST_REPO" show "$RESOLVED:scripts/$SCRIPT" > "$TMP" 2>/dev/null; then
		echo "shared.sh: scripts/$SCRIPT not found at pin $PIN ($RESOLVED) in $BUILDHOST_REPO" >&2
		exit 1
	fi
	chmod +x "$TMP"
	mv -f "$TMP" "$DST"
fi

RETRO_SHARED_CALLER_REPO="$(basename "$REPO_ROOT")"
export RETRO_SHARED_CALLER_REPO

export RETRO_SHARED_WRAPPER="$SELF_PATH"
export OLDMAC_BUILDHOST_REPO="$BUILDHOST_REPO"

if [ "$RESOLVE_ONLY" -eq 1 ]; then
	echo "$DST"
	exit 0
fi

exec "$DST" "$@"

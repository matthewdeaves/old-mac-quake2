#!/usr/bin/env bash
# push.sh - run the gate, then push; the one way agents push this repo.
#
# usage: scripts/push.sh [git push arguments...]
#
# Same scheme as old-mac-build-host: the gate runs first with no connection to GitHub open,
# the passed tree is recorded in .git/gate-passed, and .githooks/pre-push skips the gate for
# that identical, clean tree. A plain `git push` still runs the gate inside the hook.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"
[ -z "$(git status --porcelain)" ] || { echo "push.sh: uncommitted changes; commit first, the gate vouches for a commit" >&2; exit 1; }
PASSED="$(git rev-parse --git-path gate-passed)"
TREE="$(git rev-parse 'HEAD^{tree}')"
if [ "$(cat "$PASSED" 2>/dev/null)" = "$TREE" ]; then
	echo "push.sh: gate already passed for this exact tree"
else
	bash tests/gate.sh </dev/null
	# temp + rename, so a concurrent reader never sees half a line
	printf '%s\n' "$TREE" > "$PASSED.tmp.$$" && mv -f "$PASSED.tmp.$$" "$PASSED"
fi
exec git push "$@"

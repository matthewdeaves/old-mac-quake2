#!/usr/bin/env bash
# test-standard.sh - static checks that this port follows old-mac-build-host practice.
# Hermetic: no network, no fleet host. Needs the sibling ../old-mac-build-host checkout
# (or OLDMAC_BUILDHOST_REPO) for the shared.sh comparison; skips that one check without it.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 2
fail=0
ok () { echo "ok   $*"; }
bad () { echo "FAIL $*"; fail=1; }

pin="$(tr -d '[:space:]' < shared-scripts.pin 2>/dev/null)"
[ -n "$pin" ] && ok "shared-scripts.pin: $pin" || bad "shared-scripts.pin missing or empty"
BH="${OLDMAC_BUILDHOST_REPO:-$ROOT/../old-mac-build-host}"
if [ -d "$BH/.git" ] && git -C "$BH" rev-parse -q --verify "$pin^{commit}" >/dev/null 2>&1; then
	if git -C "$BH" show "$pin:scripts/shared.sh" | cmp -s - scripts/shared.sh; then ok "scripts/shared.sh matches $pin"
	else bad "scripts/shared.sh differs from build-host $pin (run scripts/shared.sh --self-update at that pin)"; fi
else
	echo "skip shared.sh comparison (no build-host checkout with $pin)"
fi

[ -f controls.tsv ] && ok "controls.tsv present" || bad "controls.tsv missing (docs/controls-gate.md)"
for s in check-controls.sh notary-precheck.sh; do
	grep -q "shared.sh\" $s\|shared.sh $s" "scripts/$s" 2>/dev/null && ok "scripts/$s is a shared.sh shim" || bad "scripts/$s missing or not a shared.sh shim"
done

# No hand-off reservations from port scripts; remote work runs under the --run claim.
hits="$(git grep -n -e '--handoff' -e '--take-handoff' -- 'scripts/*' 'tools/*' 'tests/*' ':!tests/test-standard.sh' 2>/dev/null || true)"
[ -z "$hits" ] && ok "no --handoff in scripts" || bad "--handoff used: $hits"

# Release images are HFS+ on an Apple Partition Map, UDZO (never APFS/GPT). Backslash-continued
# lines are joined first; comments, echo lines and docs are ignored.
# A file that is not part of this port's release path (an upstream tool, a scratch layout image)
# carries a line `# std-dmg-exempt: <reason>` and is reported, not checked.
for f in $(git grep -l -e 'hdiutil create' -- 'scripts/*' 'tools/*' ':!*.md' ':!*.txt' 2>/dev/null); do
	if r="$(grep -m1 -o 'std-dmg-exempt: .*' "$f")"; then echo "skip $f (${r})"; continue; fi
	while IFS= read -r line; do
		case "$line" in
			*"-fs HFS+"*"-layout SPUD"*|*"-layout SPUD"*"-fs HFS+"*) ok "hdiutil create in $f: HFS+ / SPUD" ;;
			*) bad "hdiutil create without -fs HFS+ -layout SPUD in $f: $(echo "$line" | cut -c1-160)" ;;
		esac
	done < <(awk '{ if (sub(/\\$/, "")) { buf = buf $0 " "; next } print buf $0; buf = "" }' "$f" \
		| grep -e 'hdiutil create' | grep -v -E '^[[:space:]]*#|echo ')
done

exit $fail

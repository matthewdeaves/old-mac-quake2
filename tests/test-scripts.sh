#!/usr/bin/env bash
# Behaviour of the deploy/package/bench scripts against fake tools in a sandbox
# PATH. Needs a sibling old-mac-build-host (OLDMAC_BUILDHOST_REPO) for
# shared.sh; exits 77 (skip) without one. No fleet, no network.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BH="${OLDMAC_BUILDHOST_REPO:-$REPO_ROOT/../old-mac-build-host}"
[ -d "$BH/.git" ] || { echo "NEEDS-BUILDHOST: no old-mac-build-host at $BH" >&2; exit 77; }
export OLDMAC_BUILDHOST_REPO="$BH"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
pass () { printf '  ok    %s\n' "$1"; }
fail () { printf '  FAIL  %s\n' "$1"; FAILED=1; }

# A fleet table with invented hosts, and fake ssh/codesign on PATH.
printf 'nodeA\talpha,alpha-two\tbench\tbuild,bench\t-\t-\n' > "$TMP/fleet.tsv"
export OLDMAC_FLEET_TSV="$TMP/fleet.tsv"
mkdir -p "$TMP/bin"
cat > "$TMP/bin/ssh" <<'FAKE'
#!/bin/sh
echo "ssh $*" >> "$FAKE_LOG"
exit "${FAKE_SSH_RC:-255}"
FAKE
cat > "$TMP/bin/codesign" <<'FAKE'
#!/bin/sh
echo "codesign $*" >> "$FAKE_LOG"
case " $* " in *"$FAKE_CODESIGN_FAIL_ON"*) [ -n "$FAKE_CODESIGN_FAIL_ON" ] && exit 1 ;; esac
exit 0
FAKE
chmod +x "$TMP/bin/ssh" "$TMP/bin/codesign"
export FAKE_LOG="$TMP/log" FAKE_CODESIGN_FAIL_ON=""
: > "$FAKE_LOG"
export BENCH_NO_LOCK=1

# run <expected rc> <expected stderr text> <name> cmd... (PATH has the fakes)
run () {
	local want="$1" text="$2" name="$3" rc=0 out; shift 3
	out="$(PATH="$TMP/bin:$PATH" "$@" 2>&1)" || rc=$?
	if [ "$rc" = "$want" ] && printf '%s' "$out" | grep -qF -- "$text"; then pass "$name"
	else fail "$name (rc=$rc, wanted $want and '$text'): $out"; fi
}

echo "sign-bundle"
IMG="$TMP/img"
mkdir -p "$IMG/Quake2.app/Contents/MacOS/SDL.framework/Versions/A" "$IMG/baseq2"
: > "$IMG/Quake2.app/Contents/MacOS/SDL.framework/stray.txt"
: > "$IMG/Quake2.app/Contents/MacOS/libSDL2.dylib"; : > "$IMG/ref_gl.so"; : > "$IMG/baseq2/game.so"
run 0 "signatures verified" "signs everything when codesign succeeds" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
[ -f "$IMG/Quake2.app/Contents/MacOS/SDL.framework/Versions/A/Resources/stray.txt" ] && pass "framework root stray is moved under Versions" || fail "stray not moved"
FAKE_CODESIGN_FAIL_ON="libSDL2.dylib" run 1 "codesign failed on" "a dylib that will not sign is fatal" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
FAKE_CODESIGN_FAIL_ON="ref_gl.so" run 1 "codesign failed on" "a loose payload that will not sign is fatal" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
FAKE_CODESIGN_FAIL_ON="Quake2.app" run 1 "codesign failed on" "an app that will not sign is fatal" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"

echo "targets come from the fleet table"
run 2 "unknown target: nosuch" "bench.sh refuses an alias not in the table" "$REPO_ROOT/scripts/bench.sh" nosuch demo1 640x480
run 2 "unknown target: nosuch" "deploy.sh refuses an alias not in the table" "$REPO_ROOT/scripts/deploy.sh" nosuch
run 2 "unknown target: nosuch" "screenshot.sh refuses an alias not in the table" "$REPO_ROOT/scripts/screenshot.sh" nosuch
: > "$FAKE_LOG"
run 1 "" "deploy.sh accepts a table alias, then needs a build" "$REPO_ROOT/scripts/deploy.sh" alpha-two
grep -q 'ssh .* alpha-two rsync --version' "$FAKE_LOG" && pass "deploy.sh probes the host's rsync with BatchMode and ConnectTimeout" || fail "deploy.sh rsync probe missing"
grep -q 'ConnectTimeout=10' "$FAKE_LOG" || fail "ssh without ConnectTimeout"

echo "make-dmg / parallel-bench"
run 1 "DMG_HOST" "make-dmg.sh requires DMG_HOST" env -u DMG_HOST "$REPO_ROOT/scripts/make-dmg.sh" t
run 2 "usage" "parallel-bench.sh needs legs" "$REPO_ROOT/scripts/parallel-bench.sh"
run 2 "no reachable legs" "parallel-bench.sh drops unreachable legs" "$REPO_ROOT/scripts/parallel-bench.sh" alpha:1440x900

echo
[ "$FAILED" = 0 ] && { echo "all passed"; exit 0; }
echo "FAILED"; exit 1

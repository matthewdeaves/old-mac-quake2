#!/usr/bin/env bash
# Behaviour of the deploy/package/bench scripts against fake tools in a sandbox
# PATH. No fleet, no network. Two modes:
#   full     OLDMAC_BUILDHOST_REPO names an old-mac-build-host checkout: the real
#            shared scripts at the pinned revision run.
#   fixture  otherwise (CI, no access to the private build-host): the scripts run
#            from a sandbox copy whose shared.sh is a stub answering only what
#            these tests ask of the shared scripts.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
pass () { printf '  ok    %s\n' "$1"; }
fail () { printf '  FAIL  %s\n' "$1"; FAILED=1; }

# A fleet table with invented hosts, and fake ssh/codesign on PATH.
printf 'nodeA\talpha,alpha-two\tbench\tbuild,bench\t-\t-\nnodeB\tbeta\tbench\tbench\trv351\t-\n' > "$TMP/fleet.tsv"
export OLDMAC_FLEET_TSV="$TMP/fleet.tsv"

if [ -n "${OLDMAC_BUILDHOST_REPO:-}" ]; then
	[ -d "$OLDMAC_BUILDHOST_REPO/.git" ] || { echo "OLDMAC_BUILDHOST_REPO is not a checkout: $OLDMAC_BUILDHOST_REPO" >&2; exit 2; }
	echo "mode: full (shared scripts from $OLDMAC_BUILDHOST_REPO)"
else
	echo "mode: fixture (stub shared.sh)"
	mkdir -p "$TMP/repo/scripts" "$TMP/shared"
	cp "$REPO_ROOT/tests/fixtures/macho-archs.sh" "$TMP/shared/macho-archs.sh"
	cp -R "$REPO_ROOT/scripts/." "$TMP/repo/scripts/"
	cp -R "$REPO_ROOT/MacOSX" "$REPO_ROOT/shared-scripts.pin" "$TMP/repo/"
	mkdir -p "$TMP/repo/docs"; cp "$REPO_ROOT/docs/CONTROLS.md" "$TMP/repo/docs/"
	REPO_ROOT="$TMP/repo"
	# parallel-bench.sh stamps the commit it runs
	git -C "$REPO_ROOT" init -q && git -C "$REPO_ROOT" add -A >/dev/null
	git -C "$REPO_ROOT" -c user.name=fixture -c user.email=fixture@example.invalid commit -q -m fixture
	printf '#!/bin/sh\nexit 0\n' > "$TMP/shared/clear-launch-quarantine.sh"
	chmod +x "$TMP/shared/clear-launch-quarantine.sh"
	# Stub of the shared.sh interface: fleet-hosts.sh over $OLDMAC_FLEET_TSV,
	# macho-archs.sh running the vendored canonical copy, --resolve to a stub file,
	# gui-precondition.sh passing, launch-game.sh failing.
	cat > "$REPO_ROOT/scripts/shared.sh" <<'STUB'
#!/bin/sh
[ "$1" != --resolve ] || { echo "$STUB_SHARED/$2"; exit 0; }
case "$1" in
fleet-hosts.sh)
	shift
	case "${1:-}" in --native|--os) exit 1 ;; esac
	awk -F'\t' -v cap="$([ "${1:-}" = --cap ] && echo "$2")" -v gpu="$([ "${1:-}" = --gpu ] && echo "$2")" '
		/^#/ || NF < 4 { next }
		gpu != "" && $5 != gpu { next }
		cap != "" { n = split($4, c, ","); ok = 0; for (i = 1; i <= n; i++) if (c[i] == cap) ok = 1; if (!ok) next }
		{ n = split($2, a, ","); for (i = 1; i <= n; i++) print a[i] }' "$OLDMAC_FLEET_TSV" ;;
gui-precondition.sh) exit 0 ;;
macho-archs.sh) shift; exec sh "$STUB_SHARED/macho-archs.sh" "$@" ;;
*) echo "stub shared.sh: $1 is not stubbed" >&2; exit 1 ;;
esac
STUB
	chmod +x "$REPO_ROOT/scripts/shared.sh"
	export STUB_SHARED="$TMP/shared"
fi
mkdir -p "$TMP/bin"
cat > "$TMP/bin/ssh" <<'FAKE'
#!/bin/sh
echo "ssh $*" >> "$FAKE_LOG"
[ -z "${FAKE_SSH_OUT:-}" ] || echo "$FAKE_SSH_OUT"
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
: > "$IMG/Quake2.app/Contents/MacOS/libSDL2.dylib"; : > "$IMG/Quake2.app/Contents/MacOS/ref_gl.so"; : > "$IMG/Quake2.app/Contents/MacOS/game.so"; : > "$IMG/Quake2.app/Contents/MacOS/q2ded"
run 0 "signatures verified" "signs everything when codesign succeeds" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
[ -f "$IMG/Quake2.app/Contents/MacOS/SDL.framework/Versions/A/Resources/stray.txt" ] && pass "framework root stray is moved under Versions" || fail "stray not moved"
FAKE_CODESIGN_FAIL_ON="libSDL2.dylib" run 1 "codesign failed on" "a dylib that will not sign is fatal" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
FAKE_CODESIGN_FAIL_ON="ref_gl.so" run 1 "codesign failed on" "a bundled renderer that will not sign is fatal" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
FAKE_CODESIGN_FAIL_ON="Quake2.app" run 1 "codesign failed on" "an app that will not sign is fatal" "$REPO_ROOT/scripts/sign-bundle.sh" "$IMG"
# No codesign on PATH (an image staged on Linux): the framework root is still tidied.
: > "$IMG/Quake2.app/Contents/MacOS/SDL.framework/stray2.txt"
if ! command -v codesign >/dev/null 2>&1; then
	"$REPO_ROOT/scripts/sign-bundle.sh" "$IMG" >/dev/null 2>&1
	[ -f "$IMG/Quake2.app/Contents/MacOS/SDL.framework/Versions/A/Resources/stray2.txt" ] && [ ! -e "$IMG/Quake2.app/Contents/MacOS/SDL.framework/stray2.txt" ] \
	  && pass "framework root is tidied without codesign" || fail "stray left at the framework root without codesign"
fi

echo "targets come from the fleet table"
run 2 "unknown target: nosuch" "bench.sh refuses an alias not in the table" "$REPO_ROOT/scripts/bench.sh" nosuch demo1 640x480
run 2 "unknown target: nosuch" "deploy.sh refuses an alias not in the table" "$REPO_ROOT/scripts/deploy.sh" nosuch
run 2 "unknown target: nosuch" "screenshot.sh refuses an alias not in the table" "$REPO_ROOT/scripts/screenshot.sh" nosuch
: > "$FAKE_LOG"
run 1 "" "deploy.sh accepts a table alias, then needs a build" "$REPO_ROOT/scripts/deploy.sh" alpha-two
grep -q 'ssh .* alpha-two rsync --version' "$FAKE_LOG" && pass "deploy.sh probes the host's rsync with BatchMode and ConnectTimeout" || fail "deploy.sh rsync probe missing"
grep -q 'ConnectTimeout=10' "$FAKE_LOG" || fail "ssh without ConnectTimeout"

run 3 "REFUSING fullscreen at 1024x768" "bench.sh refuses any WxH on an rv351 host with no native size on record" "$REPO_ROOT/scripts/bench.sh" beta demo1 1024x768
G5_WINDOWED=1 run 255 "WINDOWED" "bench.sh lets an rv351 host bench windowed" "$REPO_ROOT/scripts/bench.sh" beta demo1 1024x768
out="$(PATH="$TMP/bin:$PATH" RETRO_BENCH_LOCK=alpha "$REPO_ROOT/scripts/bench.sh" alpha demo1 1024x768 2>&1)" || true
case "$out" in *REFUSING*) fail "rv351 rail applied to a host without the gpu marker" ;; *) pass "bench.sh does not apply the rv351 rail to other hosts" ;; esac

echo "stage-common / make-dmg"
# shellcheck source=scripts/stage-common.sh
. "$REPO_ROOT/scripts/stage-common.sh"
BUILD="$TMP/build"; mkdir -p "$BUILD/baseq2"
: > "$BUILD/quake2"; : > "$BUILD/ref_gl.so"; : > "$BUILD/baseq2/game.so"; : > "$BUILD/q2ded"
stage_bundle "$BUILD" "$TMP/staged" v9.9 >/dev/null
[ -f "$TMP/staged/Quake2.app/Contents/Resources/autoexec-ppc750.cfg" ] && [ -f "$TMP/staged/Quake2.app/Contents/MacOS/q2ded" ] && [ -f "$TMP/staged/Quake2.app/Contents/MacOS/game.so" ] && [ -f "$TMP/staged/Quake2.app/Contents/MacOS/ref_gl.so" ] \
	&& [ ! -e "$TMP/staged/ref_gl.so" ] && [ ! -e "$TMP/staged/q2ded" ] && [ ! -e "$TMP/staged/baseq2/game.so" ] \
	&& pass "stage_bundle puts the renderer, game and server inside the app, nothing loose" || fail "stage_bundle layout"
grep -q 'oldmac-v9.9' "$TMP/staged/Quake2.app/Contents/Info.plist" && grep -q 'CFBundleVersion' "$TMP/staged/Quake2.app/Contents/Info.plist" \
	&& pass "stage_bundle stamps the version without PlistBuddy" || fail "version stamp"
! grep -q '//' "$TMP/staged/Quake2.app/Contents/Resources/autoexec-ppc750.cfg" && pass "shipped cfgs are comment-stripped" || fail "cfg not stripped"
# make-dmg with a real five-slice fat header (printf-built) and an ssh whose image mount always fails: every
# attempt is reported, then the run ends FATAL instead of shipping unverified.
mkdir -p "$TMP/dmgbin"
# fat header, 5 slices: ppc750 ppc7400 ppc970 i386 x86_64 (cputype/subtype, 12 zero bytes each)
printf '\312\376\272\276\0\0\0\5\0\0\0\22\0\0\0\11\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\22\0\0\0\12\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\22\0\0\0\144\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\7\0\0\0\3\0\0\0\0\0\0\0\0\0\0\0\0\1\0\0\7\0\0\0\3\0\0\0\0\0\0\0\0\0\0\0\0' > "$BUILD/quake2"
cat > "$TMP/dmgbin/ssh" <<'FAKE'
#!/bin/sh
case " $* " in *" bash -s "*) cat >/dev/null; exit 7 ;; esac
exit 0
FAKE
printf '#!/bin/sh\nexit 0\n' > "$TMP/dmgbin/rsync"
chmod +x "$TMP/dmgbin/ssh" "$TMP/dmgbin/rsync"
DMG_HOST=nodeA Q2_BUILD_DIR="$BUILD" \
	run 1 "could not mount or hash the image on nodeA (attempt 3)" "make-dmg.sh retries a failed image mount, then fails" \
	env PATH="$TMP/dmgbin:$TMP/bin:$PATH" "$REPO_ROOT/scripts/make-dmg.sh" t9

echo "join-smoke / check-frames / q2-launch"
FAKE_SSH_RC=0 FAKE_SSH_OUT=quake2 run 2 "a game is already running" "join-smoke.sh aborts while another game runs on the host" "$REPO_ROOT/scripts/join-smoke.sh" alpha 192.0.2.1:27910
run 1 "usage" "check-frames.sh needs a machine" "$REPO_ROOT/scripts/check-frames.sh"
# shellcheck source=scripts/q2-launch.sh
. "$REPO_ROOT/scripts/q2-launch.sh"
Q2_PID=""; q2_stop alpha && pass "q2_stop with nothing launched is a no-op" || fail "q2_stop with no pid"
rc=0; PATH="$TMP/bin:$PATH" q2_launch alpha 30 +set x 1 >/dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] && [ -z "$Q2_PID" ] && pass "q2_launch on an unreachable host fails and records no pid" || fail "q2_launch rc=$rc pid=$Q2_PID"

echo "make-dmg / parallel-bench"
run 1 "DMG_HOST" "make-dmg.sh requires DMG_HOST" env -u DMG_HOST "$REPO_ROOT/scripts/make-dmg.sh" t
run 2 "usage" "parallel-bench.sh needs legs" "$REPO_ROOT/scripts/parallel-bench.sh"
run 2 "no reachable legs" "parallel-bench.sh drops unreachable legs" "$REPO_ROOT/scripts/parallel-bench.sh" alpha:1440x900

echo "smoke_verdict (dmg-hooks.sh)"
# shellcheck source=scripts/dmg-hooks.sh
. "$REPO_ROOT/scripts/dmg-hooks.sh"
# shellcheck disable=SC2034 # smoke_verdict (sourced above) reads HOST for its messages
HOST=nodeA
printf 'Desktop is 800x600.\nSDL SetVideoMode failed: No video mode large enough for 800x600\n' > "$TMP/novideo.log"
rc=0; smoke_verdict "$TMP/novideo.log" 1 "" >/dev/null || rc=$?
[ "$rc" = 3 ] && pass "a host with no fullscreen mode is exit 3 (NOT TESTED, the fanout's SMOKE-SKIP), not a fail" || fail "no-video-mode log gave rc=$rc, want 3"
for cv in gl_bloom gl_msaa_samples gl_mode gl_customwidth gl_customheight vid_fullscreen vid_desktopfullscreen gl_swapinterval; do
	printf '"%s" is "1"\n' "$cv"
done > "$TMP/ok.log"
rc=0; smoke_verdict "$TMP/ok.log" 0 "" >/dev/null || rc=$?
[ "$rc" = 0 ] && pass "all eight cvars read back passes" || fail "full read-back gave rc=$rc, want 0"
rc=0; smoke_verdict "$TMP/ok.log" 1 "" >/dev/null || rc=$?
[ "$rc" = 1 ] && pass "a shared-smoke failure stays a failure" || fail "rc 1 in gave rc=$rc out"
grep -v gl_bloom "$TMP/ok.log" > "$TMP/missing.log"
rc=0; smoke_verdict "$TMP/missing.log" 0 "" >/dev/null || rc=$?
[ "$rc" = 4 ] && pass "a missing cvar read-back is exit 4" || fail "missing cvar gave rc=$rc, want 4"

# The Linux Jenkins container has no hdiutil or codesign: the Mac-only preflight must not exist
# there (it would fail every fan-out deploy with "image would not mount locally"), and the
# slice check moves to EXPECT_ARCHS in the config.
mkdir -p "$TMP/nomac"   # PATH holds only bash, so a Mac's /usr/bin/hdiutil cannot leak in
ln -sf "$(command -v bash)" "$TMP/nomac/bash"
rc=0; env -i PATH="$TMP/nomac" "$TMP/nomac/bash" -c "command -v hdiutil >/dev/null && exit 9; . '$REPO_ROOT/scripts/dmg-hooks.sh'; declare -F preflight_local" >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && pass "without hdiutil the Mac-only preflight_local is not defined" || fail "preflight_local defined without hdiutil/codesign (rc=$rc; 9 = this machine has hdiutil)"
slices="$(bash -c ". '$REPO_ROOT/scripts/dmg-port.conf'; echo \"\${EXPECT_ARCHS[*]}|\$ARCH_BIN\"")"
[ "$slices" = "ppc750 ppc7400 ppc970 x86_64 i386 arm64|Quake2.app/Contents/MacOS/quake2" ] && pass "dmg-port.conf names the six slices and the binary for the target-side check" || fail "EXPECT_ARCHS/ARCH_BIN: $slices"

# arm64-lease.sh run outside a lease: no VM answers, so it must stop with a clear
# message before shipping anything (a closed local port stands in for "no lease").
mkdir -p "$TMP/lease/arm64-bundle"; : > "$TMP/lease/arm64-bundle/MANIFEST.sha256"
rc=0; out="$(ARM64_LEASE_DIR="$TMP/lease" ARM64_VM_SSH="-p 1 nobody@127.0.0.1" "$REPO_ROOT/scripts/arm64-lease.sh" run 2>&1)" || rc=$?
case "$out" in *"no lease right now"*) [ "$rc" = 1 ] && pass "arm64-lease run with no lease stops with exit 1 and says so" || fail "arm64-lease run rc=$rc";; *) fail "arm64-lease run did not report 'no lease': $out";; esac
rc=0; out="$(ARM64_LEASE_DIR="$TMP/none" "$REPO_ROOT/scripts/arm64-lease.sh" run 2>&1)" || rc=$?
case "$out" in *"no bundle"*) pass "arm64-lease run without a bundle says to run bundle first";; *) fail "arm64-lease run without bundle: $out";; esac
rc=0; out="$(ARM64_LEASE_DIR="$TMP/none" "$REPO_ROOT/scripts/arm64-lease.sh" sign "$TMP/none" 2>&1)" || rc=$?
case "$out" in *"no Quake2.app"*) pass "arm64-lease sign refuses a directory with no Quake2.app";; *) fail "arm64-lease sign without app: $out";; esac

echo
[ "$FAILED" = 0 ] && { echo "all passed"; exit 0; }
echo "FAILED"; exit 1

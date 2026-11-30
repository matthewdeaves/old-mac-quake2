#!/usr/bin/env bash
# scripts/bench-adapter.sh -- quake2's port adapter for the shared bench-evidence
# contract (build-host#104). Port-owned, like dmg-port.conf/dmg-hooks.sh: never
# synced from old-mac-build-host, never edited there. Contract:
# old-mac-build-host/docs/bench-evidence.md. Sourced by scripts/bench-evidence.sh.
#
# Wraps scripts/bench.sh, which already encodes every safety rail this port
# needs: the per-host TIMEOUT/COOLDOWN table, the rv351 (R300/Leopard)
# non-native-fullscreen hazard guard (docs/adr/0008), the shared-fleet busy
# check, and per-host TARGET metadata. This adapter does not re-implement any
# of that -- it runs bench.sh for exactly one run and reads the same
# qconsole.log bench.sh itself already produces.
#
# RETRO_BENCH_LOCK is already exported by bench-evidence.sh (to $HOST) before
# this file is sourced, so bench.sh's own re-exec-under-the-picker check
# (bench.sh:120) sees a matching claim and does not try to claim the host a
# second time.

# shellcheck disable=SC2034  # read by bench-evidence.sh after sourcing
PORT=quake2

# Quake2's install is root-level (scripts/deploy.sh:308), not under any
# user's $HOME. old-mac-build-host#107 fixed bench-evidence.sh to special-
# case a leading '/' instead of always prepending $HOME, so this is the
# plain real path now (it used to need a $HOME/../../ traversal hack).
# shellcheck disable=SC2034  # read by bench-evidence.sh after sourcing
INSTALL_BIN='/Applications/Quake2/Quake2.app/Contents/MacOS/quake2'

BENCH_DEMO="${BENCH_DEMO:-demo1}"

# ref_gl.so ships INSIDE the app bundle, next to the quake2 binary in Contents/MacOS
# (and in the same build/DMG-extract directory as BENCH_ARTEFACT in a build tree:
# build.sh and make-dmg.sh both place them side by side). Declaring it here closes
# old-mac-build-host#131: a test-swapped renderer used to read fully VALID
# because only INSTALL_BIN was ever hashed (qemu#15/QemuMac#19 confounded a
# re-bench this way). BENCH_ARTEFACT is exported by whoever calls
# bench-evidence.sh, so it's already in this adapter's environment -- no
# extra plumbing needed. Left unset when BENCH_ARTEFACT isn't (matches
# bench-evidence.sh's own existing INVALID-for-missing-BENCH_ARTEFACT check,
# so this never needs a second "unset" reason of its own).
if [ -n "${BENCH_ARTEFACT:-}" ]; then
	# shellcheck disable=SC2034  # read by bench-evidence.sh after sourcing
	EXTRA_ARTEFACT_LOCAL=("$(dirname "$BENCH_ARTEFACT")/ref_gl.so")
	# shellcheck disable=SC2034  # read by bench-evidence.sh after sourcing
	EXTRA_ARTEFACT_REMOTE=('/Applications/Quake2/Quake2.app/Contents/MacOS/ref_gl.so')
fi

# Resolution is never guessed here, for the same reason as quake3's adapter
# (docs/adr/0008): bench.sh itself REFUSES a non-native fullscreen switch on
# an rv351 host (the R300/Leopard hard-hang hazard), so this adapter does not add a
# second, silently-guessed source of truth -- it just forwards the caller's
# BENCH_RES to bench.sh's own required WxH argument and lets that guard do
# its job.
bench_launch() {
	local host="$1" workdir="$3"
	local self_dir raw_dir out rc fps log_name

	if [ -z "${BENCH_RES:-}" ]; then
		{
			echo "bench-adapter: BENCH_RES=<WxH> required -- the host's confirmed"
			echo "  validated bench resolution (see the per-machine cfg comments and"
			echo "  docs/adr/0008 for the rv351 hazard: only the native size or"
			echo "  G5_WINDOWED=1 are safe there)."
		} > "$workdir/log.txt"
		echo fps > "$workdir/stats.unit"
		echo "EXIT=2"
		echo "PID="
		return
	fi

	self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
	raw_dir="$workdir/raw"
	mkdir -p "$raw_dir"

	# RUNS=1: bench-evidence.sh/bench-compare.sh own the round and cold-start
	# discipline (the first round per side is dropped in bench-compare.sh), so
	# one evidence bundle is one bench.sh run, not bench.sh's own 3-run
	# median. BENCH_CSV/BENCH_RAW_DIR redirected into the evidence workdir so
	# a bench-evidence pass never writes into the git-tracked
	# benchmarks/results.csv or benchmarks/raw/ -- the same redirection the
	# Jenkins bench jobs already use (.claude/rules/commands.md).
	out="$(BENCH_CSV="$workdir/results.csv" BENCH_RAW_DIR="$raw_dir" \
		"$self_dir/bench.sh" "$host" "$BENCH_DEMO" "$BENCH_RES" 1 2>&1)"
	rc=$?
	printf '%s\n' "$out" > "$workdir/log.txt"

	log_name="$(ls -t "$raw_dir"/*_run1.log 2>/dev/null | head -1)"
	[ -n "$log_name" ] && cp "$log_name" "$workdir/engine.log"

	fps="$(printf '%s\n' "$out" | grep -oE -- '-> [0-9]+\.[0-9]+ fps' | tail -1 | awk '{print $2}')"
	[ -n "$fps" ] && printf '%s\n' "$fps" > "$workdir/stats.txt"
	echo fps > "$workdir/stats.unit"

	echo "EXIT=$rc"
	echo "PID="
}

# bench.sh always blocks until its one run completes or its per-host TIMEOUT
# fires (see the TARGET case table in bench.sh), so bench_launch never leaves
# PID non-empty and this is never called live -- kept only to satisfy the
# adapter contract, same as quake3's.
bench_liveness() {
	:
}

# Read back from the SAME live qconsole.log bench.sh's own run just wrote on
# the target (~/.yq2/baseq2/qconsole.log, FS_Gamedir() -- see bench.sh's
# header comment), not the requested flags. This is a fresh, independent
# read rather than reusing bench_launch's local copy, because
# bench_effective_config only receives $host (bench-evidence.sh:151), and
# bench_launch ran inside a command substitution subshell whose own variables
# don't survive back into this call.
bench_effective_config() {
	local host="$1" cmd out
	cmd='grep -E "GL_RENDERER|^\"gl_bloom\" is |^\"gl_bloom_darken\" is |^\"gl_msaa_samples\" is |^\"gl_mode\" is |^\"gl_customwidth\" is |^\"gl_customheight\" is |^\"vid_fullscreen\" is |^\"vid_desktopfullscreen\" is |^\"gl_swapinterval\" is " ~/.yq2/baseq2/qconsole.log 2>/dev/null'
	if [ "$host" = workstation ]; then
		out="$(bash -c "$cmd")"
	else
		out="$(ssh -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "$host" "$cmd" 2>/dev/null)"
	fi
	printf '%s\n' "$out" | sed -n \
		-e 's/^GL_RENDERER: */renderer=/p' \
		-e 's/^"\([a-zA-Z_0-9]*\)" is "\([^"]*\)".*/\1=\2/p'
}

#!/usr/bin/env bash
# Run a Q2 timedemo benchmark on a target machine.
# Assumes the bundle is already deployed (scripts/deploy.sh first).
#
# usage: scripts/bench.sh <alias|workstation|qemu-*> <demo> <WxH> [runs]
#   alias: any host in scripts/shared.sh fleet-hosts.sh
#   Aliases are partitions: one OS is booted at a time on a multi-boot Mac.
#   demo:  demo1 | demo2 | demo3   (the .dm2 suffix is added automatically)
#   WxH:   1024x768 | 640x480 | ...
#   runs:  default 3
#
# env:
#   NOTES        free-form annotation appended to the CSV `notes` column,
#                followed by the current commit's subject line. Use this
#                to distinguish "Phase A baseline" from a cherry-pick or
#                experiment. Default: "Phase A baseline".
#   COMMIT       override the recorded commit hash (parallel-bench.sh
#                exports this so a long matrix run tags consistently).
#   EXTRA        extra +set tokens appended to the engine cmdline. Used for
#                A/B'ing cvars against the production autoexec without a
#                rebuild or redeploy.
#                Example: EXTRA='+set gl_overbrightbits 4'
#
#                USE +set, NOT +cmd. This block used to say +cmd "set X Y",
#                which is the Quake 1 / Half-Life spelling. In Quake II `cmd`
#                FORWARDS ITS TEXT TO THE SERVER (Cmd_ForwardToServer), so it
#                never touches a local cvar. An EXTRA built that way is not an
#                error and prints no warning: the engine starts, the demo
#                runs, a plausible number comes out, and both legs of the A/B
#                have silently measured the shipped config. That is how the
#                2026-06-06 stencil rows came to be believed. See issue #7.
#
#                +set works because Qcommon_Init applies the command-line
#                early commands a SECOND time, at misc.c:500
#                (Cbuf_AddEarlyCommands(true)), which runs AFTER the bundle's
#                per-arch autoexec block. So an explicit +set overrides the
#                production default, which is what the autoexec's own comment
#                at misc.c:365 promises.
#
#                Sanity-check any A/B before believing it: run one leg with a
#                cvar that MUST move the frame rate, and confirm it does. Not
#                gl_picmip, which needs a vid_restart to take effect.
#   BENCH_CSV    override the output CSV path. Default benchmarks/results.csv
#                is git-tracked and every row is meant to be committed with
#                the narrated decision it supports (old-mac-build-host#15: an
#                automated caller with nobody curating a commit per row
#                should point this at a gitignored path instead).
#   BENCH_RAW_DIR override the raw qconsole.log directory. Default
#                benchmarks/raw/ is ALSO git-tracked (old-mac-build-host#28);
#                redirect this alongside BENCH_CSV, not just the CSV alone.
#   BENCH_OUT_DIR fallback base for both of the above when BENCH_CSV/
#                BENCH_RAW_DIR are themselves unset (old-mac-build-host#135):
#                bench-evidence.sh exports this for a peer running this
#                port's bench through its shared evidence pipeline, so that
#                run's output never lands in this repo's tracked tree.
#                Explicit BENCH_CSV/BENCH_RAW_DIR still win when both are
#                set; only unset dimensions fall back to BENCH_OUT_DIR.
#   BENCH_DESKTOP_FULLSCREEN 0 or 1; overrides vid_desktopfullscreen for
#                non-R300 targets. Use 1 when measuring the shipped same-mode
#                fullscreen path. The iMac G5 safety rail remains authoritative.
#
# CSV columns (results.csv):
#   timestamp     UTC ISO-8601, captured at row-write time
#   commit        short SHA
#   build_type    fat | per-target | unknown — detected on the target
#                 by which layout is in /Applications/Quake2/
#   machine       ssh alias
#   cpu / gpu / os    read from the machine at run time (META_SCRIPT)
#   demo / res    demo file basename, WxH
#   runN_fps      one column per run
#   median_fps    mean(run2,run3) for RUNS>=3 to drop the cold-cache
#                 first run; mean(run1,run2) for RUNS==2; run1 for RUNS==1
#   notes         free-form (NOTES env) | commit subject line
#
# Q2 timedemo differs from Q1 in two ways:
#   * demo files have a .dm2 extension and live inside pak0.pak (the
#     baseq2/demos/*.dm2 virtual path), not on disk under demos/
#   * playback is initiated via `demomap demo1.dm2`, not `playdemo demo1`
#   * the fps line is `N frames, X.X seconds: Y.Y fps` (no leading "X
#     seconds" line — single Com_Printf in cl_network.c:311)
#
# Q2's qconsole.log is written by default (logfile cvar default = 1, via
# misc.c:233). No -condebug flag needed — but we still `+set logfile 2`
# to flush after every Com_Printf so the watchdog's grep on the log
# file catches the fps line even if the engine is mid-buffering.
#
# Log path: yquake2 writes qconsole.log to the user's *writable* gamedir,
# which is ~/.yq2/baseq2/qconsole.log (FS_Gamedir() — see
# common/clientserver.c:110, filesystem.c). NOT baseq2/ next to the
# binary, which is read-only as far as the engine is concerned.
#
# Resolution control: 5.11 selects from a fixed mode table via gl_mode
# (0..N). For arbitrary resolutions we use gl_mode=-1 + gl_customwidth +
# gl_customheight (r_main.c:1066-1069 "a bit hackish approach to enable
# custom resolutions").
#
# output: appends row to benchmarks/results.csv
#         saves raw qconsole.log to benchmarks/raw/

set -euo pipefail

TARGET="${1:?usage: $0 <target> <demo> <WxH> [runs]}"

# Claim this machine for the whole run. See scripts/pick-bench-host.sh.
#
# Re-exec under the picker rather than acquire-here-and-trap: bash traps REPLACE
# rather than compose, so a release trap installed at the top of a script that
# later sets its own trap is silently discarded, and the machine stays claimed
# until the stale reclaim. `--run` makes the lock a property of the INVOCATION,
# so it is released however this exits, and no caller has to remember to do it.
#
# The lock lives on the target, so it serialises across repos, agents and
# workstations, not just this checkout. It also refuses a host booted into an OS
# its alias does not name, which the multi-boot machines otherwise allow.
#
# RETRO_BENCH_LOCK names the machine claimed further up the chain, which is what
# stops the re-exec below recursing. Compare it against the target rather than
# testing whether it is set: a step that targets a DIFFERENT machine still has
# to claim that one, and the emptiness test skipped it silently. Issue #19.
# BENCH_NO_LOCK=1 skips the lock, for when the picker itself is what you are
# debugging. It is not a way to get past a machine someone else is using.
_PICK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pick-bench-host.sh"
if [ "${RETRO_BENCH_LOCK:-}" != "$TARGET" ] && [ "${BENCH_NO_LOCK:-0}" != 1 ] && [ -x "$_PICK" ]; then
	export RETRO_BENCH_LOCK="$TARGET"
	exec "$_PICK" --run "$TARGET" "bench" -- "$0" "$@"
fi
DEMO="${2:?demo (demo1|demo2|demo3)}"
RES="${3:?resolution WxH}"
RUNS="${4:-3}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/q2-launch.sh"

SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4"
W="${RES%x*}"; H="${RES#*x}"

# Reject a malformed resolution instead of silently benching nonsense.
# On 2026-06-06 nine runs were recorded with RES="1" — almost certainly
# `bench.sh <alias> demo1 1` meant as "1 run". The parameter expansions above
# then yielded W=1 H=1, so the engine rendered a 1x1 pixel frame and reported
# 108-128 fps. Those numbers went into docs/STATUS.md and the machine configs
# as evidence that stencil shadows cost only ~15% and sat "well above the
# floor". The real figure at 1024x768 is 38.8 fps. A bench that measures the
# wrong thing is worse than no bench: it gets quoted.
case "$RES" in
  [0-9]*x[0-9]*) ;;
  *) echo "bench.sh: resolution must be WxH (e.g. 1024x768), got '$RES'" >&2
     echo "  usage: $0 <target> <demo> <WxH> [runs]  — runs is the FOURTH arg" >&2
     exit 2 ;;
esac

# ---- iMac G5 (ATI R300 / Leopard) headless-safety rail ---------------
# The Radeon 9600 (R300) Leopard driver HARD-HANGS the whole OS on a
# fullscreen video-mode SWITCH to a non-native resolution: grey screen,
# no ping, no SSH, fans to max (the SMU thermal failsafe) — recoverable
# ONLY by the physical power button. A same-mode fullscreen request at
# the native panel resolution is a display CAPTURE with no mode change,
# which the driver survives cleanly (QuakeSpasm got 119 fps that way).
# So on the G5 we force fullscreen to the native 1440x900 panel and
# REFUSE any other resolution under fullscreen. Set G5_WINDOWED=1 to
# bench windowed (vid_fullscreen 0) instead — safe at any res and
# recoverable over SSH worst-case; use it for first bring-up.
# VID_FS = vid_fullscreen, VID_DFS = vid_desktopfullscreen. Both are set
# EXPLICITLY on the cmdline below so the measured mode never depends on a
# leftover config.cfg from a prior production launch (which may have
# archived vid_desktopfullscreen 1 on an iMac).
VID_FS=1
case "${BENCH_DESKTOP_FULLSCREEN:-}" in
  "") VID_DFS=0 ;;
  0|1) VID_DFS="$BENCH_DESKTOP_FULLSCREEN" ;;
  *) echo "bench.sh: BENCH_DESKTOP_FULLSCREEN must be 0 or 1" >&2; exit 2 ;;
esac
if [ "$TARGET" = workstation ] && [ -z "${BENCH_DESKTOP_FULLSCREEN:-}" ]; then
  # The production arm64 profile uses a same-mode desktop capture. The older
  # mode-switch path has separately produced a black, stuck window on this
  # class, so it is not a valid proxy for player settings.
  VID_DFS=1
fi
if [ "$TARGET" = "imac-g5" ]; then
  G5_NATIVE_RES="1440x900"   # 17" iMac G5 panel; 20" model would be 1680x1050
  if [ "${G5_WINDOWED:-0}" = "1" ]; then
    VID_FS=0
    echo "[bench imac-g5] WINDOWED (vid_fullscreen 0) — safe at any res, SSH-recoverable"
  elif [ "$RES" != "$G5_NATIVE_RES" ]; then
    echo "[bench imac-g5] REFUSING fullscreen at non-native $RES — the R300 driver" >&2
    echo "  hard-hangs the OS on a non-native mode switch (needs the power button)." >&2
    echo "  Use RES=$G5_NATIVE_RES (native, same-mode capture) or set G5_WINDOWED=1." >&2
    exit 3
  else
    # Native res via the CAPTURE path (vid_desktopfullscreen 1) — guaranteed
    # no mode switch, the only R300-safe fullscreen.
    VID_DFS=1
    echo "[bench imac-g5] native-res same-mode CAPTURE $G5_NATIVE_RES (R300-safe)"
  fi
fi

# Any alias in the fleet table, the local workstation, or a qemu-* VM.
if [ "$TARGET" != workstation ]; then
  case "$TARGET" in
    qemu-*) ;;
    *) FLEET="$("$REPO_ROOT/scripts/shared.sh" fleet-hosts.sh)"
       printf '%s\n' "$FLEET" | grep -qxF -- "$TARGET" || {
         echo "unknown target: $TARGET (not in the fleet table; see scripts/shared.sh fleet-hosts.sh)" >&2; exit 2; } ;;
  esac
fi
HOST="$TARGET"

# `workstation` is the canonical picker's local target. All other aliases use
# SSH, but the benchmark itself and its evidence format stay identical.
host_exec () {
  if [ "$HOST" = workstation ]; then
    /bin/sh -c "$1"
  else
    ssh $SSH_OPTS "$HOST" "$1"
  fi
}
host_fetch () {
  local relative="$1" destination="$2"
  if [ "$HOST" = workstation ]; then
    cp "$HOME/$relative" "$destination"
  else
    scp $SSH_OPTS -q "$HOST:$relative" "$destination"
  fi
}
host_game_processes () {
  host_exec '
    ps ax -o pid,ucomm 2>/dev/null | sed 1d | while IFS= read -r line; do
      pid=$(printf "%s\n" "$line" | sed "s/^[[:space:]]*//; s/[[:space:]].*$//")
      exe=$(printf "%s\n" "$line" | sed "s/^[[:space:]]*[0-9][0-9]*[[:space:]]*//; s/[[:space:]]*$//")
      base=${exe##*/}
      case "$base" in
        xash3d|xash3d.bin|quake2|q2ded|quake3|ioquake3|ioq3ded|quakespasm|alephone|alephone-ppc-test|AlephOne|Marathon)
          printf "%s %s\n" "$pid" "$base" ;;
      esac
    done'
}

# The bench fleet is SHARED — multiple Claude agents (this Q2 port + the
# QuakeSpasm Q1 sister project) drive the same Macs. A second game on a box
# already running one corrupts the measurement and can wedge a fullscreen box.
# Bail if anything Quake-ish is live; FORCE=1 overrides a stale process.
BUSY="$(host_game_processes)"
if [ -n "$BUSY" ] && [ "${FORCE:-0}" != "1" ]; then
  echo "[bench $HOST] ABORT — $HOST is already running a game (shared bench):" >&2
  echo "$BUSY" | sed 's/^/    /' >&2
  echo "[bench $HOST] wait for it to finish, or re-run with FORCE=1 if it is stale." >&2
  exit 2
fi

COMMIT="${COMMIT:-$(git -C "$REPO_ROOT" rev-parse --short HEAD)}"
COMMIT_SUBJECT=$(git -C "$REPO_ROOT" log -1 --format=%s "$COMMIT" 2>/dev/null | tr ',' ';' | head -c 80)
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# BENCH_CSV/BENCH_RAW_DIR override the output paths. Both default to the
# git-tracked historical record (benchmarks/results.csv, benchmarks/raw/),
# where every row and log is committed alongside the narrated decision it
# supports (never a bare number, see docs/mistakes/). An automated caller (e.g.
# a Jenkins bench job) that has no human curating a commit per run should
# point BOTH at a gitignored path instead — old-mac-build-host#28 caught
# BENCH_CSV alone still leaving qconsole.log copies in the tracked
# benchmarks/raw/.
RAW_DIR="${BENCH_RAW_DIR:-${BENCH_OUT_DIR:+$BENCH_OUT_DIR/raw}}"
RAW_DIR="${RAW_DIR:-$REPO_ROOT/benchmarks/raw}"
CSV="${BENCH_CSV:-${BENCH_OUT_DIR:+$BENCH_OUT_DIR/results.csv}}"
CSV="${CSV:-$REPO_ROOT/benchmarks/results.csv}"
mkdir -p "$RAW_DIR" "$(dirname "$CSV")"

# Hardware/OS metadata for the CSV, read from the machine in one round trip
# (cpu, gpu, os; "unknown" where the OS cannot say) and the timedemo budget:
# PowerPC boxes get BENCH_TIMEOUT 300 s and a 5 s BENCH_COOLDOWN (the Rage 128
# can wedge the display if runs follow each other too fast), others 60 s / 1 s.
META_SCRIPT='
cpu=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F": " "/CPU Type|Processor Name/{t=\$2} /CPU Speed|Processor Speed/{v=\$2} END{if (t != \"\") print t \" \" v}")
gpu=$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F": " "/Chipset Model/{print \$2; exit}")
echo "${cpu:-unknown}"; echo "${gpu:-unknown}"; echo "$(sw_vers -productVersion 2>/dev/null || echo unknown)"; uname -p'
if [ "$HOST" = workstation ]; then
  META_CPU="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || sysctl -n hw.model 2>/dev/null || echo 'Apple Silicon')"
  META_GPU="$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model:/{print $2; exit}')"
  META_GPU="${META_GPU:-Apple GPU}"
  META_OS="$(sw_vers -productVersion 2>/dev/null || echo unknown)"
  ARCH="$(uname -p)"
else
  META_OUT="$(host_exec "$META_SCRIPT")"
  META_CPU="$(printf '%s\n' "$META_OUT" | sed -n 1p | tr ',' ';')"
  META_GPU="$(printf '%s\n' "$META_OUT" | sed -n 2p | tr ',' ';')"
  META_OS="$(printf '%s\n' "$META_OUT" | sed -n 3p | tr ',' ';')"
  ARCH="$(printf '%s\n' "$META_OUT" | sed -n 4p)"
fi
case "$ARCH" in
  powerpc) TIMEOUT="${BENCH_TIMEOUT:-300}"; COOLDOWN="${BENCH_COOLDOWN:-5}" ;;
  *)       TIMEOUT="${BENCH_TIMEOUT:-60}";  COOLDOWN="${BENCH_COOLDOWN:-1}" ;;
esac

# Detect which build flavour is on the host: fat universal binary lives
# inside Quake2.app/Contents/MacOS/; per-target lives in the deploy root.
# Captures the binary's actual Mach-O architectures via `file` so the
# CSV row pins down exactly what was tested.
BUILD_TYPE=$(host_exec 'if [ -f /Applications/Quake2/Quake2.app/Contents/MacOS/quake2 ]; then
  echo "fat"
elif [ -f /Applications/Quake2/quake2 ]; then
  echo "per-target"
else
  echo "unknown"
fi' 2>/dev/null || echo "unknown")

# Notes: caller-supplied free-form context (e.g. NOTES="Phase A baseline").
# Commas are sanitised to semicolons so CSV stays parseable. The commit
# subject is always appended automatically so future-you can read why a
# row exists without having to cross-ref the git log.
# EXTRA goes in the notes, always. Without it an A/B writes two rows that are
# identical in every column a reader can see -- same machine, same demo, same
# resolution, different fps -- and nothing says which leg was which. Measured
# 2026-08-22: a gl_farsee A/B on one box produced exactly that pair, 40.90 and
# 41.10, indistinguishable in the data. The mode is recorded for the same
# reason: quake3 found six settings free WINDOWED and -9.7% fullscreen, so a
# figure without its mode ranks settings but cannot say where a floor breaks.
BENCH_COND="mode=$([ "$VID_FS" = 1 ] && echo fullscreen || echo windowed)"
[ "${VID_DFS:-0}" = 1 ] && BENCH_COND="mode=desktopfullscreen"
[ -n "${EXTRA:-}" ] && BENCH_COND="$BENCH_COND EXTRA=${EXTRA}"
NOTES_RAW="${NOTES:-Phase A baseline} | $BENCH_COND | $COMMIT_SUBJECT"
NOTES_CSV=$(echo "$NOTES_RAW" | tr ',' ';' | head -c 240)

# CSV header (initialize once). Atomic via bash noclobber (set -C →
# O_CREAT|O_EXCL), so two parallel bench.sh procs racing on a missing
# CSV produce exactly one header row.
( set -C; echo "timestamp,commit,build_type,machine,cpu,gpu,os,demo,res,run1_fps,run2_fps,run3_fps,median_fps,notes" > "$CSV" ) 2>/dev/null || true

# Orphan cleanup. The per-run teardown below already handles the normal path;
# this only fires when the SCRIPT dies (Ctrl-C, a parent shell going away, a
# killed background job) with the engine still up on the target. That orphan
# keeps rendering fullscreen with nobody polling it, and the next thing to touch
# the machine launches on top of it — power-button territory on the Rage 128 and
# the R300. Same TERM-grace-KILL policy as the run loop; costs nothing on a
# normal exit because there is no engine left to find.
bench_cleanup () {
  q2_stop "$HOST" >/dev/null 2>&1 || true
}
trap bench_cleanup EXIT INT TERM

# Tag the raw log with EXTRA when this is an A/B leg. Without it a same-day
# A/B (different EXTRA, same commit/target/demo/res) silently overwrites the
# earlier leg's raw qconsole.log -- results.csv still records both rows
# correctly since EXTRA is in the notes column, but the raw evidence for
# every leg but the last is gone. Real incident: hit doing a 3-way A/B on
# a modern Mac for #33. Same fix as quakespasm/scripts/bench.sh:260-269.
# Long EXTRA strings blow past the filesystem's 255-byte name limit, so cap
# the readable part and append a hash of the FULL string for uniqueness.
CVAR_TAG=""
if [ -n "${EXTRA:-}" ]; then
  CVAR_SLUG="$(printf '%s' "$EXTRA" | tr -cs 'A-Za-z0-9' '_' | sed 's/^_//; s/_$//')"
  if [ "${#CVAR_SLUG}" -gt 60 ]; then
    CVAR_HASH="$(printf '%s' "$EXTRA" | shasum -a 256 | cut -c1-8)"
    CVAR_SLUG="$(printf '%s' "$CVAR_SLUG" | cut -c1-60)_$CVAR_HASH"
  fi
  CVAR_TAG="_$CVAR_SLUG"
fi

# A locked or shielded console makes a launched game run behind loginwindow and
# capture black (old-mac-build-host#88). That is untested, not a measurement.
if [ "$HOST" = workstation ]; then
  "$(dirname "$_PICK")/shared.sh" gui-precondition.sh || exit 1
else
  "$(dirname "$_PICK")/shared.sh" gui-precondition.sh "$HOST" || exit 1
fi

declare -a FPS
for i in $(seq 1 $RUNS); do
  echo "[bench $TARGET $DEMO $RES] run $i/$RUNS"
  # Engine path (fat Quake2.app vs flat ./quake2) and CWD are resolved by
  # q2-launch.sh. TERM only, never KILL: Panther's display LUT corrupts if
  # Quake is hard-killed mid-fullscreen, so SDL always gets to restore it.
  # Launch through the shared launch-game.sh (#108): it refuses while any game
  # is already up on the host, and the stop below is TERM only. The old inline
  # `&` + killall -KILL is gone.
  q2_pretidy "$HOST" || true
  host_exec "rm -f ~/.yq2/baseq2/qconsole.log" || true
  # shellcheck disable=SC2086 # EXTRA is a space-separated cvar list on purpose
  q2_launch "$HOST" $((TIMEOUT + 120)) -nolauncher \
    +set vid_fullscreen "$VID_FS" +set vid_desktopfullscreen "$VID_DFS" +set vid_gamma 1 \
    +set gl_mode -1 +set gl_customwidth "$W" +set gl_customheight "$H" \
    +set gl_swapinterval 0 \
    +set s_initsound 0 \
    +set logfile 2 \
    +set timedemo 1 \
    ${EXTRA:-} \
    +gl_bloom +gl_bloom_darken +gl_msaa_samples +gl_mode \
    +gl_customwidth +gl_customheight +vid_fullscreen \
    +vid_desktopfullscreen +gl_swapinterval \
    +demomap "$DEMO.dm2" || { echo "[bench $TARGET] launch refused or failed on $HOST (rc=$?)" >&2; exit 1; }
  # Poll for the timedemo result on the host; one ssh, not one per second.
  # Panther's /bin/sleep is integer-only.
  host_exec "j=0
    while [ \$j -lt $TIMEOUT ]; do
      if [ -f ~/.yq2/baseq2/qconsole.log ] && \\
         grep -q 'frames.*seconds.*fps' ~/.yq2/baseq2/qconsole.log 2>/dev/null; then break; fi
      kill -0 $Q2_PID 2>/dev/null || break
      sleep 1; j=\$((j+1))
    done
    true" 2>&1 | grep -v "^$" | tail -3 || true
  q2_stop "$HOST" || { echo "[bench $TARGET] engine could not be stopped on $HOST, quit it by hand" >&2; exit 1; }
  # Post-run cooldown: gives the GPU driver time to restore display state.
  # Critical on a Rage 128 box where the LUT can hang the machine if the
  # next run starts before the driver settles.
  sleep "$COOLDOWN"

  LOG_NAME="${COMMIT}_${TARGET}_${DEMO}_${RES}${CVAR_TAG}_run${i}.log"
  host_fetch ".yq2/baseq2/qconsole.log" "$RAW_DIR/$LOG_NAME" || true
  EFFECTIVE_CVARS="gl_bloom gl_bloom_darken gl_msaa_samples gl_mode gl_customwidth gl_customheight vid_fullscreen vid_desktopfullscreen gl_swapinterval"
  EFFECTIVE_SUMMARY=""
  MISSING_EFFECTIVE=""
  for cv in $EFFECTIVE_CVARS; do
    line=$(grep -E "^\"$cv\" is \"" "$RAW_DIR/$LOG_NAME" 2>/dev/null | tail -1 || true)
    if [ -n "$line" ]; then
      value=$(printf '%s\n' "$line" | awk -F'"' '{print $4}')
      EFFECTIVE_SUMMARY="${EFFECTIVE_SUMMARY}${cv}=${value} "
    else
      MISSING_EFFECTIVE="$MISSING_EFFECTIVE $cv"
    fi
  done
  FPS_VAL=$(grep -E 'frames.*seconds.*fps' "$RAW_DIR/$LOG_NAME" 2>/dev/null | tail -1 | awk -F': ' '{print $2}' | awk '{print $1}' || true)
  if [ -n "$MISSING_EFFECTIVE" ]; then
    echo "  -> missing live cvar read-back:$MISSING_EFFECTIVE" >&2
    FPS_VAL=""
  else
    echo "  -> effective: ${EFFECTIVE_SUMMARY% }"
  fi
  FPS+=("${FPS_VAL:-NA}")
  echo "  -> ${FPS_VAL:-NA} fps"
done

# Median rule: drop run1 (cold) if we have 3+ runs.
if [ "$RUNS" -ge 3 ] && [ "${FPS[1]:-NA}" != "NA" ] && [ "${FPS[2]:-NA}" != "NA" ]; then
  MEDIAN=$(awk -v a="${FPS[1]}" -v b="${FPS[2]}" 'BEGIN{printf "%.2f", (a+b)/2}')
elif [ "$RUNS" -eq 2 ] && [ "${FPS[0]:-NA}" != "NA" ] && [ "${FPS[1]:-NA}" != "NA" ]; then
  MEDIAN=$(awk -v a="${FPS[0]}" -v b="${FPS[1]}" 'BEGIN{printf "%.2f", (a+b)/2}')
else
  MEDIAN="${FPS[$((RUNS-1))]:-NA}"
fi

echo "$TS,$COMMIT,$BUILD_TYPE,$TARGET,$META_CPU,$META_GPU,$META_OS,$DEMO,$RES,${FPS[0]:-NA},${FPS[1]:-NA},${FPS[2]:-NA},$MEDIAN,$NOTES_CSV" >> "$CSV"
echo "[bench] $TARGET ($BUILD_TYPE) $DEMO $RES median = $MEDIAN fps  →  $CSV"

NA=0; for v in "${FPS[@]}"; do [ "$v" = "NA" ] && NA=$((NA+1)); done
if [ "$NA" -gt 0 ]; then
  echo "[bench] FAIL: $NA/${RUNS} run(s) NA on $TARGET $DEMO $RES — see $RAW_DIR/${COMMIT}_${TARGET}_${DEMO}_${RES}${CVAR_TAG}_run*.log" >&2
  exit 1
fi

#!/usr/bin/env bash
# Run the bench matrix on every reachable machine concurrently.
# Adapted from the QuakeSpasm sister project's parallel-bench.sh.
#
# Cuts wall time roughly to the slowest leg vs running
# them serially. CSV row appends and raw log filenames are independent
# per machine, so legs never collide.
#
# usage: scripts/parallel-bench.sh [--reset] [--quick|--full] <alias>...
#
#   <alias>...   the legs to run, from `scripts/shared.sh fleet-hosts.sh --cap bench`.
#                Pick ONE alias per physical machine: aliases of a multi-boot
#                Mac are partitions, and the bench lock refuses a partition that
#                is not the booted OS. <alias>:WxH[,WxH] gives one leg its own
#                resolutions (the R300 iMac G5 needs its native panel res).
#   --reset      starts fresh epoch — backs up results.csv to
#                results.csv.bak.<ts> if non-empty, then wipes
#                results.csv + raw/. Use only when starting a brand
#                new optimization round.
#   --quick      demo1 only × both resolutions × 3 runs (default).
#                demo2 fills in only on a non-quick run. (demo3.dm2 doesn't
#                ship in the retail pak0 — verified empirically.)
#
# Env-var overrides (take precedence):
#   DEMOS="demo1"                       default: "demo1 demo2 demo3", or "demo1" with --quick
#   RESES="1024x768 640x480"            default: "1024x768 640x480"
#   RUNS=3                              default: 3
#   NOTES="Phase B group-draw"          appended to each row's notes column
#
# Pre-flight: scripts/deploy.sh <alias> for each target.
#
# Safety:
#   - CSV header init in bench.sh is atomic (bash noclobber).
#   - CSV row appends are atomic on Linux/macOS for writes < PIPE_BUF (4 KB);
#     our rows are ~140 B so rows from machines won't interleave.
#   - Raw log filenames include the machine name, so legs never collide.
#   - SSH connections to all hosts are independent.

set -euo pipefail

RESET=0
QUICK=1
CANDIDATES=()
for arg in "$@"; do
  case "$arg" in
    --reset)   RESET=1 ;;
    --quick)   QUICK=1 ;;
    --full)    QUICK=0 ;;
    -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
    -*)        echo "unknown arg: $arg" >&2; exit 2 ;;
    *)         CANDIDATES+=("$arg") ;;
  esac
done
[ "${#CANDIDATES[@]}" -gt 0 ] || { echo "usage: $0 [--reset] [--quick|--full] <alias>...  (see scripts/shared.sh fleet-hosts.sh --cap bench)" >&2; exit 2; }

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CSV="$REPO_ROOT/benchmarks/results.csv"
RAW="$REPO_ROOT/benchmarks/raw"

# Pin commit + subject for the whole grid (bench.sh honors $COMMIT if set,
# else falls back to its own git rev-parse). Without this, a side commit
# during a long parallel run would tag rows inconsistently.
COMMIT=$(git -C "$REPO_ROOT" rev-parse --short HEAD)
export COMMIT
echo "[parallel-bench] tagging all rows with commit $COMMIT"

if [ "$RESET" -eq 1 ]; then
  if [ -s "$CSV" ] && [ "$(wc -l < "$CSV")" -gt 1 ]; then
    BACKUP="$CSV.bak.$(date -u +%Y%m%dT%H%M%SZ)"
    cp "$CSV" "$BACKUP"
    echo "[parallel-bench] --reset: backed up existing results.csv → $BACKUP"
  fi
  rm -rf "$RAW"
  mkdir -p "$RAW"
  rm -f "$CSV"
  echo "[parallel-bench] --reset: wiped raw/ and results.csv (fresh epoch)"
fi

# Active legs: the aliases given, those that answer ssh.
ACTIVE_LEGS=()
declare -A LEG_ONLY_RESES
for SPEC in "${CANDIDATES[@]}"; do
  LEG="${SPEC%%:*}"
  case "$SPEC" in *:*) LEG_ONLY_RESES[$LEG]="$(printf '%s' "${SPEC#*:}" | tr ',' ' ')" ;; esac
  # Liveness probe so we don't burn 10 minutes waiting for an offline
  # box to time out. 5s connect timeout is plenty on a wired LAN.
  if ssh -o ConnectTimeout=5 -o BatchMode=yes "$LEG" true 2>/dev/null; then
    ACTIVE_LEGS+=("$LEG")
  else
    echo "[parallel-bench] $LEG unreachable — skipping"
  fi
done

if [ "${#ACTIVE_LEGS[@]}" -eq 0 ]; then
  echo "[parallel-bench] no reachable legs — nothing to do" >&2
  exit 2
fi

if [ "$QUICK" -eq 1 ]; then
  DEMOS="${DEMOS:-demo1}"
  RESES="${RESES:-1024x768 640x480}"
  RUNS="${RUNS:-3}"
  LABEL="quick"
else
  DEMOS="${DEMOS:-demo1 demo2}"   # demo3.dm2 absent from retail pak0; demo1+demo2 are the available set
  RESES="${RESES:-1024x768 640x480}"
  RUNS="${RUNS:-3}"
  LABEL="full"
fi
export DEMOS RESES RUNS

echo "[parallel-bench] mode=$LABEL  legs=${ACTIVE_LEGS[*]}  demos=$DEMOS  reses=$RESES  runs=$RUNS"

# There is deliberately NO pre-flight stale-process kill here.
#
# There used to be: a loop that sshed to all eight legs at once and ran
# TERM-grace-KILL on quake2. It ran before anything was claimed, so it did not
# merely share a busy machine, it terminated the timedemo of whoever held the
# lock. They got back a short or missing fps line rather than an error, which is
# the hardest kind of result to notice is wrong. See issue #18.
#
# Deleting it costs nothing. bench.sh:275-277 already runs the same
# TERM-grace-KILL immediately before every single run, and does it while holding
# the lock on that machine. The pre-flight was doing a second time, unclaimed,
# what the claimed path does anyway.
#
# The reachability probe above is left unclaimed on purpose: `ssh <leg> true`
# starts nothing and changes nothing, and claiming a box to ask whether it
# answers would queue behind whoever is using it and defeat the point of a
# liveness check.

# Launch each leg as a background full-bench-style matrix sweep over
# its own subprocess. Each call to bench.sh writes its row directly to
# the shared CSV; small atomic appends + per-machine raw log filenames
# mean no inter-leg interference.
LOG_DIR="/tmp/q2-parallel-bench-logs"
mkdir -p "$LOG_DIR"
declare -A LEG_PID LEG_RC LEG_LOG
for LEG in "${ACTIVE_LEGS[@]}"; do
  LEG_LOG[$LEG]="$LOG_DIR/${LEG}.log"
done

echo "[parallel-bench] start: $(date)"
for LEG in "${ACTIVE_LEGS[@]}"; do
  (
    # bench.sh refuses non-native fullscreen on an R300 box (ADR 0008): give
    # that leg its panel's res as <alias>:WxH instead of the shared sweep.
    LEG_RESES="${LEG_ONLY_RESES[$LEG]:-$RESES}"
    for R in $LEG_RESES; do
      for D in $DEMOS; do
        "$REPO_ROOT/scripts/bench.sh" "$LEG" "$D" "$R" "$RUNS"
      done
    done
  ) > "${LEG_LOG[$LEG]}" 2>&1 &
  LEG_PID[$LEG]=$!
  printf "[parallel-bench] %-12s pid=%s  log=%s\n" "$LEG" "${LEG_PID[$LEG]}" "${LEG_LOG[$LEG]}"
done

# Wait for every leg, capturing rc — we want the partial CSV either way.
for LEG in "${ACTIVE_LEGS[@]}"; do
  RC=0
  wait "${LEG_PID[$LEG]}" || RC=$?
  LEG_RC[$LEG]=$RC
done

echo "[parallel-bench] done: $(date)"
echo "[parallel-bench] leg exit codes:"
for LEG in "${ACTIVE_LEGS[@]}"; do
  printf "  %-12s rc=%s\n" "$LEG" "${LEG_RC[$LEG]}"
done

echo
echo "=== rows for $COMMIT ==="
{ head -1 "$CSV"; grep ",$COMMIT," "$CSV" || true; } | column -t -s,

ANY_FAIL=0
for LEG in "${ACTIVE_LEGS[@]}"; do
  [ "${LEG_RC[$LEG]}" -ne 0 ] && ANY_FAIL=1
done
[ "$ANY_FAIL" -ne 0 ] && exit 1 || exit 0

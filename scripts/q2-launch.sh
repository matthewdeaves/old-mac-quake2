# shellcheck shell=bash
# q2-launch.sh - source me. The one way this repo starts the engine on a fleet
# host: through the shared launch-game.sh (build-host#147, our #108), which
# refuses while ANY game is already running there, arms a guest-side watchdog,
# and stops with TERM first.
#
#   q2_launch HOST MAX_SECS ENGINE_ARG...   sets Q2_PID; returns 3 if refused
#   q2_stop   HOST                          one TERM to Q2_PID, never KILL (ADR 0009); 1 if it survived
#   q2_pretidy HOST                         TERM a stale quake2 of ours (no KILL)
#
# Engine path: fat deploys ship Quake2.app/Contents/MacOS/quake2, per-target
# deploys a flat ./quake2; both run with CWD=/Applications/Quake2 so basedir=.
# finds ref_gl.so and baseq2/. launch-game.sh (shared-v25) execs `sh -c` in the
# remote shell whose pid it reports, and the script ends in `exec $E`, so that
# pid stays the engine's.
_Q2L_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
Q2_PID=""
# shellcheck source=scripts/ssh-opts.sh
. "$_Q2L_DIR/ssh-opts.sh"

q2_launch () {
  local host="$1" max="$2"; shift 2
  local body a out rc
  body='cd /Applications/Quake2 && if [ -x ./Quake2.app/Contents/MacOS/quake2 ]; then E=./Quake2.app/Contents/MacOS/quake2; else E=./quake2; fi; exec $E'
  for a in "$@"; do body="$body $(printf '%q' "$a")"; done
  rc=0
  out="$("$_Q2L_DIR/shared.sh" launch-game.sh "$host" quake2 --max-secs "$max" -- sh -c "$body")" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"
  Q2_PID="${out##*PID }"
  case "$Q2_PID" in ''|*[!0-9]*) Q2_PID=""; echo "q2_launch: no pid in '$out'" >&2; return 1 ;; esac
}

q2_stop () {
  local host="$1" pid="$Q2_PID"
  [ -n "$pid" ] || return 0
  "$_Q2L_DIR/shared.sh" launch-game.sh --stop "$host" "$pid" >/dev/null 2>&1 && { Q2_PID=""; return 0; }
  # launch-game.sh --stop sent its one TERM. Never KILL a game (fleet rule: a killed GL
  # fullscreen game skips display teardown and has hard-hung a G5); builds since the
  # client-sigterm-quit change quit cleanly on TERM, INT and HUP in every state (ADR 0009).
  # A survivor is left for a person.
  echo "q2_stop: pid $pid on $host survived the one TERM; NOT sending KILL, quit it by hand" >&2
  return 1
}

q2_pretidy () {
  local host="$1" cmd='if killall -TERM quake2 2>/dev/null; then sleep 3; fi; true'
  if [ "$host" = workstation ]; then /bin/sh -c "$cmd"; else ssh $SSH_OPTS "$host" "$cmd"; fi
}

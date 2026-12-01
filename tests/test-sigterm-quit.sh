#!/usr/bin/env bash
# The client must quit cleanly on SIGTERM/SIGINT/SIGHUP (a hard death of a
# fullscreen GL client can wedge the R300 driver). Source checks plus a host
# harness over the real signalhandler.c. No window, no fleet access.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
chk () { if grep -Eq "$2" "$repo_root/$1"; then echo "  ok    $3"; else echo "  FAIL  $3"; fail=1; fi; }
sh_c=yquake2/src/backends/unix/signalhandler.c
chk $sh_c 'signal\(SIGTERM, terminate\)' "client registers terminate for SIGTERM"
chk $sh_c 'signal\(SIGINT, terminate\)' "client registers terminate for SIGINT"
chk $sh_c 'signal\(SIGHUP, terminate\)' "client registers terminate for SIGHUP"
chk $sh_c 'signal\(SIGSEGV, signalhandler\)' "crash handlers unchanged"
chk yquake2/src/common/misc.c 'volatile sig_atomic_t quitnextframe' "flag is volatile sig_atomic_t"
chk yquake2/src/backends/unix/main.c 'if \(quitnextframe\)' "unix main loop checks the flag"
chk yquake2/src/backends/sdl/input.c 'case SDL_QUIT:' "SDL_QUIT is a quit request"
chk yquake2/src/backends/sdl/input.c 'Cmd_ExecuteText\(EXEC_APPEND, "quit' "SDL_QUIT queues quit through the refresher import table"
# input.c is linked into ref_gl.so: it must not name the executable's flag (Darwin link error)
if grep -q quitnextframe "$repo_root/yquake2/src/backends/sdl/input.c"; then echo "  FAIL  ref_gl's input.c references quitnextframe (undefined in ref_gl.so)"; fail=1; else echo "  ok    ref_gl's input.c does not reference the executable's flag"; fi
# the check must sit inside the while loop, before Qcommon_Frame (runs in every client state)
if awk '/while \(1\)/{w=1} w&&/quitnextframe/{q=1} w&&/Qcommon_Frame\(/{print (q?"ok":"bad"); exit}' \
  "$repo_root/yquake2/src/backends/unix/main.c" | grep -q ok; then echo "  ok    flag checked before Qcommon_Frame each iteration"; else echo "  FAIL  flag check not ahead of Qcommon_Frame"; fail=1; fi
[ "$fail" = 0 ] || exit 1

compiler="${CC:-cc}"
if ! command -v "$compiler" >/dev/null 2>&1; then
  if command -v docker >/dev/null 2>&1; then
    exec docker run --rm --init --network host -v "$repo_root":/src:ro -w /src ubuntu:24.04 bash -c \
      "apt-get update -qq && apt-get install -y -qq gcc libc6-dev >/dev/null && bash tests/test-sigterm-quit.sh"
  fi
  echo "NEEDS-CC: no C compiler and no docker" >&2; exit 77
fi
tmp="$(mktemp -d "${TMPDIR:-/tmp}/q2-sigterm.XXXXXX")"; trap 'rm -rf "$tmp"' EXIT
"$compiler" -std=gnu99 -Wall -I"$repo_root/yquake2/src/backends/unix" \
  "$repo_root/tests/sigterm-quit.c" "$repo_root/yquake2/src/backends/unix/signalhandler.c" -o "$tmp/h"
"$tmp/h"

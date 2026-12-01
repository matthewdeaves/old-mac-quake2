#!/usr/bin/env bash
# gate.sh - everything that must pass before a push (scripts/push.sh runs it).
# Hermetic: no fleet host, no network. Mirrors .github/workflows/ci.yml plus tests/test-standard.sh.
# Tools missing on this machine (shellcheck, gcc) run via docker --init; with no docker the step prints SKIP.
set -uo pipefail
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1
fail=0
step () { local n="$1"; shift; echo "== $n"; if "$@"; then echo "ok   $n"; else echo "FAIL $n"; fail=1; fi; }

syntax () { local rc=0 f; for f in scripts/*.sh tests/*.sh .githooks/pre-push; do bash -n "$f" || { echo "syntax error: $f"; rc=1; }; done
	for f in scripts/*.py; do python3 -I -m py_compile "$f" || rc=1; done; return $rc; }
# SC2337 (grep -q after a pipe under pipefail) is excluded: newer shellcheck flags dozens of long-standing, harmless uses.
lint () {
	if command -v shellcheck >/dev/null 2>&1; then shellcheck -S warning -e SC2337 scripts/*.sh tests/*.sh
	elif command -v docker >/dev/null 2>&1; then
		docker run --rm --init -v "$PWD:/mnt:ro" -w /mnt koalaman/shellcheck-alpine sh -c 'shellcheck -S warning -e SC2337 scripts/*.sh tests/*.sh'
	else echo "SKIP shellcheck (no shellcheck, no docker)"; fi
}
step "shell/python syntax" syntax
step "shellcheck" lint
step "repo invariants" bash tests/test-repo.sh
step "mach-o archs parser" bash tests/test-macho-archs.sh
step "script behaviour (fixture mode)" bash tests/test-scripts.sh
if command -v gcc >/dev/null 2>&1 || command -v docker >/dev/null 2>&1; then
	step "client SIGTERM quit" bash tests/test-sigterm-quit.sh
	step "renderer unit tests" bash tests/test-renderer-refactor.sh
else echo "SKIP renderer/sigterm tests (no gcc, no docker)"; fi
step "port standard" bash tests/test-standard.sh
[ "$fail" = 0 ] && echo "gate: PASS" || echo "gate: FAIL"
exit "$fail"

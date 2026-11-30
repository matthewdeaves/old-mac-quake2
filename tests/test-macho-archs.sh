#!/usr/bin/env bash
# scripts/macho-archs.sh is a shim onto the pinned canonical script, which names
# Mach-O slices from header bytes alone. Fixtures are tiny printf files: no
# otool, no lipo, no Mac.
#   full     OLDMAC_BUILDHOST_REPO set: the shim runs the real canonical script
#            at the pin through the real shared.sh, and the vendored copy used by
#            fixture mode is checked against it.
#   fixture  otherwise (CI has no access to the private build-host): the shim
#            runs from a sandbox whose shared.sh stub execs the vendored copy.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
pass () { printf '  ok    %s\n' "$1"; }
fail () { printf '  FAIL  %s\n' "$1"; FAILED=1; }

SB="$TMP/repo"
mkdir -p "$SB/scripts"
cp "$REPO_ROOT/scripts/macho-archs.sh" "$REPO_ROOT/scripts/dmg-hooks.sh" "$SB/scripts/"
if [ -n "${OLDMAC_BUILDHOST_REPO:-}" ]; then
	echo "mode: full (canonical script from $OLDMAC_BUILDHOST_REPO)"
	cp "$REPO_ROOT/scripts/shared.sh" "$SB/scripts/"
	cp "$REPO_ROOT/shared-scripts.pin" "$SB/"
	canon="$(OLDMAC_BUILDHOST_REPO="$OLDMAC_BUILDHOST_REPO" "$REPO_ROOT/scripts/shared.sh" --resolve macho-archs.sh)"
	cmp -s "$canon" "$REPO_ROOT/tests/fixtures/macho-archs.sh" \
		&& pass "vendored fixture copy is byte-identical to the pinned canonical script" \
		|| fail "tests/fixtures/macho-archs.sh differs from the pinned canonical script (refresh it)"
else
	echo "mode: fixture (stub shared.sh over the vendored canonical copy)"
	cp "$REPO_ROOT/tests/fixtures/macho-archs.sh" "$TMP/canonical.sh"
	cat > "$SB/scripts/shared.sh" <<STUB
#!/bin/sh
[ "\$1" = macho-archs.sh ] || { echo "stub shared.sh: \$1 is not stubbed" >&2; exit 1; }
shift
exec sh "$TMP/canonical.sh" "\$@"
STUB
	chmod +x "$SB/scripts/shared.sh"
fi
SHIM="$SB/scripts/macho-archs.sh"

# be32 N -> printf escapes for a big-endian u32; le32 likewise little-endian.
oct () { printf '\\%03o' "$1"; }
be32 () { oct $(( ($1 >> 24) & 255 )); oct $(( ($1 >> 16) & 255 )); oct $(( ($1 >> 8) & 255 )); oct $(( $1 & 255 )); }
le32 () { oct $(( $1 & 255 )); oct $(( ($1 >> 8) & 255 )); oct $(( ($1 >> 16) & 255 )); oct $(( ($1 >> 24) & 255 )); }
# thin_be MAGIC CPU SUB / thin_le MAGIC CPU SUB: a 12-byte header
thin_be () { printf "$(be32 "$1")$(be32 "$2")$(be32 "$3")"; }
thin_le () { printf "$(le32 "$1")$(le32 "$2")$(le32 "$3")"; }
# fat "cpu sub" ...: fat header, big-endian, 20-byte arch entries
fat () {
	local s n=$# a
	s="$(be32 $((0xcafebabe)))$(be32 "$n")"
	for a in "$@"; do set -- $a; s="$s$(be32 "$1")$(be32 "$2")$(be32 0)$(be32 0)$(be32 0)"; done
	printf "$s"
}

check () {  # name expected file
	local got
	got=$("$SHIM" "$3" 2>/dev/null) || got="exit $?"
	[ "$got" = "$2" ] && pass "$1" || fail "$1: got '$got', want '$2'"
}

F="$TMP/f"; mkdir -p "$F"
thin_be $((0xfeedface)) 18 10 > "$F/ppc7400";  check "thin big-endian ppc7400" ppc7400 "$F/ppc7400"
thin_be $((0xfeedface)) 18 0 > "$F/ppc";       check "generic ppc is named ppc" ppc "$F/ppc"
thin_be $((0xfeedface)) 18 $((0x80000009)) > "$F/caps"; check "capability bits masked off the subtype" ppc750 "$F/caps"
thin_le $((0xfeedfacf)) 16777223 3 > "$F/x86_64"; check "thin little-endian x86_64" x86_64 "$F/x86_64"
thin_le $((0xfeedfacf)) 16777228 0 > "$F/arm64";  check "thin little-endian arm64" arm64 "$F/arm64"
thin_le $((0xfeedface)) 7 3 > "$F/i386";          check "thin little-endian i386" i386 "$F/i386"
thin_be $((0xfeedface)) 63 1 > "$F/odd";          check "unknown cpu is named cpuN/M, exit 0" cpu63/1 "$F/odd"
fat "18 9" "18 10" "18 100" "16777223 3" "7 3" "16777228 0" > "$F/six"
check "six-slice engine in header order" "ppc750 ppc7400 ppc970 x86_64 i386 arm64" "$F/six"
fat "18 9" "18 10" > "$F/ppcpair";  check "ppc750 + ppc7400 pair" "ppc750 ppc7400" "$F/ppcpair"
fat > "$F/fat0";                    check "fat header with no slices is rejected" "exit 1" "$F/fat0"
printf 'not a macho file' > "$F/text"; check "non-Mach-O is rejected" "exit 1" "$F/text"
check "missing file is rejected" "exit 1" "$F/nonexistent"

# Callers: dmg-hooks.sh preflight_local compares the six-slice set exactly.
mkdir -p "$TMP/bin" "$F/mnt/Quake2.app/Contents/MacOS"
for t in codesign hdiutil; do printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/$t"; chmod +x "$TMP/bin/$t"; done  # preflight_local exists only where both tools do
: > "$F/mnt/Quake2.app/Contents/MacOS/libSDL2-2.0.0.dylib"
pre () ( REPO_ROOT="$SB" PATH="$TMP/bin:$PATH"; . "$SB/scripts/dmg-hooks.sh"; preflight_local "$F/mnt" )
cp "$F/six" "$F/mnt/Quake2.app/Contents/MacOS/quake2"
pre >/dev/null 2>&1 && pass "dmg-hooks preflight accepts the six-slice engine" || fail "dmg-hooks preflight rejected six slices"
cp "$F/ppcpair" "$F/mnt/Quake2.app/Contents/MacOS/quake2"
if pre >"$TMP/pre.out" 2>&1; then fail "dmg-hooks preflight accepted a short engine"
elif grep -q 'slice mismatch: ppc750 ppc7400' "$TMP/pre.out"; then pass "dmg-hooks preflight rejects a short engine and names its slices"
else fail "dmg-hooks short-engine message: $(cat "$TMP/pre.out")"; fi

# No caller may still source the old function.
if grep -rn 'macho_archs' "$REPO_ROOT/scripts" >/dev/null; then fail "macho_archs still referenced in scripts/"; else pass "no caller uses the old macho_archs function"; fi

[ "$FAILED" = 0 ] && { echo "Mach-O architecture shim: PASS"; exit 0; }
echo "FAILED"; exit 1

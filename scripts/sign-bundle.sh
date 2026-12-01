#!/usr/bin/env bash
# Ad-hoc code-sign a staged Quake2 image directory: sign-bundle.sh <image-dir>
# (the dir holding Quake2.app; ref_gl.so, game.so and q2ded are inside it).
set -euo pipefail
IMG="${1:?usage: $0 <image-dir>}"

# macOS on arm64 refuses to map a page whose code signature does not validate
# and kills the process with CODESIGNING / Invalid Page. An INVALID signature is
# worse than none: unsigned code gets an implicit ad-hoc identity, broken code
# is rejected. Signing also gives the bundle a stable identity, so macOS stops
# re-asking for Desktop/Documents access on every single launch.
#
# Order is not optional: codesign validates a bundle's nested code when it signs
# the bundle, so anything inside must already be signed. Plain dylibs first,
# then each framework as a DIRECTORY (never by its inner binary path), then the
# .app last. Any codesign failure is fatal.
# Only symlinks and Versions/ may live at a framework root, or codesign refuses it
# with "unsealed contents present in the root directory". Tidied with or without a
# codesign here: an image staged on Linux is later Developer ID signed on a Mac, and
# that signing must see the same layout.
for fw in "$IMG"/Quake2.app/Contents/MacOS/*.framework; do
	[ -d "$fw" ] || continue
	for stray in "$fw"/*; do
		[ -e "$stray" ] || [ -L "$stray" ] || continue # empty framework
		[ -L "$stray" ] && continue
		[ "$(basename "$stray")" = "Versions" ] && continue
		mkdir -p "$fw/Versions/A/Resources"
		mv "$stray" "$fw/Versions/A/Resources/"
	done
done
if command -v codesign >/dev/null 2>&1; then
	echo "[sign-bundle] ad-hoc code-signing the staged bundle"
	SAPP="$IMG/Quake2.app"
	sign_one () {
		codesign --force --sign - "$1" >/dev/null || { echo "[sign-bundle] FATAL: codesign failed on $1" >&2; exit 1; }
	}
	while IFS= read -r -d '' f; do sign_one "$f"; done \
	  < <(find "$SAPP" -type f \( -name '*.dylib' -o -name '*.so' \) -not -path '*.framework/*' -print0)
	# q2ded is a Mach-O executable inside the bundle: sign it before the app seals it.
	if [ -f "$SAPP/Contents/MacOS/q2ded" ]; then sign_one "$SAPP/Contents/MacOS/q2ded"; fi
	for fw in "$SAPP"/Contents/MacOS/*.framework; do
		[ -d "$fw" ] || continue
		sign_one "$fw"
	done
	sign_one "$SAPP"
	codesign -v "$SAPP" >/dev/null || {
		echo "[sign-bundle] FATAL: the .app bundle signature does not validate" >&2; exit 1; }
	echo "[sign-bundle] signatures verified on the bundle"
else
echo "[sign-bundle] WARN: no codesign here; the bundle will NOT run on Apple Silicon" >&2
fi


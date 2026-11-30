#!/usr/bin/env bash
#
# arm64-lease.sh - build the arm64 slice on a leased Apple Silicon macOS VM.
#
# The arm64 slice needs a Mac with current Xcode (scripts/build-arm64.sh). Where
# that is a leased VM (wiped when the lease ends, maybe no internet, builds only
# under /tmp), the whole job is two steps run from the Linux controller:
#
#   scripts/arm64-lease.sh bundle   # any time, no VM needed: stage the bundle
#   scripts/arm64-lease.sh run      # during a lease: ship, build, fetch, wipe
#   scripts/arm64-lease.sh sign DIR # during a lease: ad-hoc sign a staged image dir on the VM
#                                   # (make-dmg.sh SIGN_CMD="scripts/arm64-lease.sh sign": Linux has no codesign)
#
# bundle  exports the committed tree (the source-stamp's own exclude list left out),
#         pre-fetches the pinned SDL2, sdl12-compat and cmake tarballs
#         (scripts/arm64-pins.sh), a copy of source-stamp.sh and a manifest.
# run     checks the manifest on the VM, runs build-arm64.sh there offline, copies
#         the products back and ALWAYS removes the VM's /tmp work dir.
#
# Results: <lease dir>/arm64/release/ (quake2 q2ded ref_gl.so baseq2/game.so
# libSDL2-2.0.0.dylib SOURCE-STAMP) and <lease dir>/arm64/.sdl12-arm64.dylib.
# Fuse them: copy arm64/release to build/arm64/release in the tree that built the
# other five slices, then `Q2_FUSE_ONLY=1 scripts/build-fat.sh` (no rebuild).
#
# env:
#   ARM64_LEASE_DIR  work dir (default <repo>/build/arm64-lease); big, keep it off /home
#   ARM64_VM_SSH     ssh words for the VM (default "-p 2222 admin@127.0.0.1": the
#                    tunnel a lease opens; there is no VM at all outside a lease)
#   ARM64_PREBUILT   dir with libSDL2-2.0.0.dylib and .sdl12-arm64.dylib from an earlier run at the
#                    same pins: the lease then compiles the engine only (minutes, not 45+)
#   ARM64_REF        git ref to export (default HEAD); it must be the commit the
#                    other five slices were built from, or build-fat.sh refuses to fuse
#
# Expected: about 10 minutes for run, about 1 for sign on a lease (SDL2 and the engine dominate), well
# under the 15-minute budget; a failed step still wipes the VM.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEASE_DIR="${ARM64_LEASE_DIR:-$REPO_ROOT/build/arm64-lease}"
BUNDLE="$LEASE_DIR/arm64-bundle"
RESULT="$LEASE_DIR/arm64"
VM_DIR=/tmp/q2-arm64-lease
VM_SIGN_DIR=/tmp/q2-sign-lease
read -r -a VM_SSH <<<"${ARM64_VM_SSH:--p 2222 admin@127.0.0.1}"
# The VM is rebuilt from a golden image per lease, so its host key never repeats.
SSH_VM=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15
	-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "${VM_SSH[@]}")

# shellcheck source=scripts/arm64-pins.sh
. "$REPO_ROOT/scripts/arm64-pins.sh"
# shellcheck source=scripts/source-stamp-excludes.sh
. "$REPO_ROOT/scripts/source-stamp-excludes.sh"

die() { echo "arm64-lease: $*" >&2; exit 1; }
sha256_of() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

# fetch_pinned <url> <sha256> <dest-file>: keep a verified copy, never trust a cached one blindly.
fetch_pinned() {
	local url="$1" sha="$2" dest="$3"
	if [ -f "$dest" ] && [ "$(sha256_of "$dest")" = "$sha" ]; then return 0; fi
	curl -fsSL -o "$dest.part" "$url" || die "download failed: $url"
	[ "$(sha256_of "$dest.part")" = "$sha" ] || { rm -f "$dest.part"; die "$url is not sha256 $sha"; }
	mv "$dest.part" "$dest"
}

cmd_bundle() {
	local ref="${ARM64_REF:-HEAD}" cache="$LEASE_DIR/vendor-cache" e
	local tar_excludes=()
	mkdir -p "$cache"
	[ -z "$(git -C "$REPO_ROOT" status --porcelain --untracked-files=no)" ] ||
		echo "arm64-lease: WARNING: the checkout has uncommitted changes; only $ref is exported" >&2
	rm -rf "$BUNDLE" && mkdir -p "$BUNDLE/src" "$BUNDLE/vendor"

	fetch_pinned "$SDL2_URL" "$SDL2_SHA256" "$cache/SDL2-$SDL2_VER.tar.gz"
	fetch_pinned "$SDL12_ARCHIVE_URL" "$SDL12_SHA256" "$cache/sdl12-compat-$SDL12_TAG.tar.gz"
	fetch_pinned "$CMAKE_URL" "$CMAKE_SHA256" "$cache/cmake-$CMAKE_VER-macos-universal.tar.gz"
	cp "$cache"/*.tar.gz "$BUNDLE/vendor/"
	# ARM64_PREBUILT=<dir holding libSDL2-2.0.0.dylib and .sdl12-arm64.dylib>: an engine-only build.
	if [ -n "${ARM64_PREBUILT:-}" ]; then
		[ -f "$ARM64_PREBUILT/libSDL2-2.0.0.dylib" ] && [ -f "$ARM64_PREBUILT/.sdl12-arm64.dylib" ] ||
			die "ARM64_PREBUILT=$ARM64_PREBUILT lacks libSDL2-2.0.0.dylib or .sdl12-arm64.dylib"
		mkdir -p "$BUNDLE/vendor/prebuilt"
		cp "$ARM64_PREBUILT/libSDL2-2.0.0.dylib" "$ARM64_PREBUILT/.sdl12-arm64.dylib" "$BUNDLE/vendor/prebuilt/"
	fi
	cp "$("$REPO_ROOT/scripts/shared.sh" --resolve source-stamp.sh)" "$BUNDLE/vendor/source-stamp.sh"

	# Leave out exactly what the stamp leaves out, so the stamp of the export is the
	# stamp of the tree the other slices were built from.
	while IFS= read -r e; do
		case "$e" in
		'') ;;
		*/) tar_excludes+=(--anchored "--exclude=${e%/}") ;;
		*) tar_excludes+=(--no-anchored "--exclude=$e") ;;
		esac
	done <<<"$SOURCE_STAMP_EXCLUDES"
	git -C "$REPO_ROOT" archive --format=tar "$ref" | tar -x -C "$BUNDLE/src" "${tar_excludes[@]}"

	# shellcheck source=/dev/null
	. "$BUNDLE/vendor/source-stamp.sh"
	source_stamp_compute "$BUNDLE/src" "$SOURCE_STAMP_EXCLUDES" > "$BUNDLE/STAMP"
	cp "$REPO_ROOT/scripts/arm64-lease-vm.sh" "$BUNDLE/vm-build.sh"
	chmod +x "$BUNDLE/vm-build.sh"
	(cd "$BUNDLE" && find . -type f ! -name MANIFEST.sha256 | LC_ALL=C sort |
		while IFS= read -r f; do printf '%s  %s\n' "$(sha256_of "$f")" "$f"; done > MANIFEST.sha256)
	echo "arm64-lease: bundle ready: $BUNDLE ($(du -sh "$BUNDLE" | cut -f1), $ref, stamp $(cut -c1-12 "$BUNDLE/STAMP"))"
}

cmd_run() {
	[ -f "$BUNDLE/MANIFEST.sha256" ] || die "no bundle; run: $0 bundle"
	"${SSH_VM[@]}" true 2>/dev/null || die "the VM does not answer (${VM_SSH[*]}): there is no lease right now"
	# Whatever happens next, leave nothing behind on the VM.
	trap '"${SSH_VM[@]}" "rm -rf $VM_DIR" 2>/dev/null || echo "arm64-lease: WARNING: could not wipe $VM_DIR on the VM" >&2' EXIT
	echo "arm64-lease: shipping the bundle to $VM_DIR"
	tar -C "$BUNDLE" -cf - . | "${SSH_VM[@]}" "rm -rf $VM_DIR && mkdir -p $VM_DIR && tar -xf - -C $VM_DIR"
	"${SSH_VM[@]}" "cd $VM_DIR && shasum -a 256 -c MANIFEST.sha256 >/dev/null && ./vm-build.sh"
	rm -rf "$RESULT" && mkdir -p "$RESULT"
	"${SSH_VM[@]}" "cd $VM_DIR/src/build/arm64 && tar -cf - release .sdl12-arm64.dylib" | tar -xf - -C "$RESULT"
	cmd_verify
}

# Sign a staged image directory (Quake2.app, ref_gl.so, q2ded, baseq2/game.so) in place.
cmd_sign() {
	local dir="${1:?usage: $0 sign <image-dir>}"
	[ -d "$dir/Quake2.app" ] || die "no Quake2.app in $dir"
	"${SSH_VM[@]}" true 2>/dev/null || die "the VM does not answer (${VM_SSH[*]}): there is no lease right now"
	trap '"${SSH_VM[@]}" "rm -rf $VM_SIGN_DIR" 2>/dev/null || echo "arm64-lease: WARNING: could not wipe $VM_SIGN_DIR on the VM" >&2' EXIT
	"${SSH_VM[@]}" "rm -rf $VM_SIGN_DIR && mkdir -p $VM_SIGN_DIR/img"
	tar -C "$dir" -cf - . | "${SSH_VM[@]}" "tar -xf - -C $VM_SIGN_DIR/img"
	"${SSH_VM[@]}" "cat > $VM_SIGN_DIR/sign-bundle.sh" < "$REPO_ROOT/scripts/sign-bundle.sh"
	"${SSH_VM[@]}" "cd $VM_SIGN_DIR && bash sign-bundle.sh img"
	"${SSH_VM[@]}" "tar -C $VM_SIGN_DIR/img -cf - ." | tar -xf - -C "$dir"
	echo "arm64-lease: signed $dir on the VM"
}

# What came back must be arm64 only, in all four products, from the bundle's source.
cmd_verify() {
	local f archs
	for f in quake2 q2ded ref_gl.so baseq2/game.so; do
		archs="$("$REPO_ROOT/scripts/macho-archs.sh" "$RESULT/release/$f")"
		[ "$archs" = arm64 ] || die "$f has slices '$archs', want 'arm64'"
	done
	[ -f "$RESULT/release/libSDL2-2.0.0.dylib" ] || die "libSDL2-2.0.0.dylib missing"
	[ "$(tr -d '[:space:]' < "$RESULT/release/SOURCE-STAMP")" = "$(tr -d '[:space:]' < "$BUNDLE/STAMP")" ] ||
		die "SOURCE-STAMP differs from the bundle's"
	echo "arm64-lease: OK, arm64 slice in $RESULT/release (stamp $(cut -c1-12 "$BUNDLE/STAMP"))"
}

case "${1:-}" in
bundle) cmd_bundle ;;
run) cmd_run ;;
verify) cmd_verify ;;
sign) shift; cmd_sign "$@" ;;
*) sed -n '3,36p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac

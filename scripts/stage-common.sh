# shellcheck shell=bash
# stage-common.sh - sourced by deploy.sh and make-dmg.sh: one definition of the
# Quake2.app + runtime layout both ship (docs/DEPLOY.md), and a portable md5.
_STAGE_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# md5_of FILE: the hash alone, on macOS (md5) and Linux (md5sum).
md5_of() {
	if command -v md5sum >/dev/null 2>&1; then md5sum "$1" | awk '{print $1}'; else md5 -q "$1"; fi
}

# stage_bundle BUILD_DIR ROOT VERSION: build ROOT/Quake2.app from the fat build
# in BUILD_DIR. ref_gl.so, game.so and q2ded (if built) go INSIDE it, in
# Contents/MacOS beside the executable, so the app's one signature covers every
# Mach-O we ship: a loose, quarantined Mach-O outside the app gets its own
# Gatekeeper check when it is dlopen()ed. ROOT/baseq2/ is left empty, for data.
stage_bundle() {
	local build="$1" root="$2" version="$3" app res cfg
	local bundle="$_STAGE_SCRIPTS/bundle" top="$_STAGE_SCRIPTS/.."
	app="$root/Quake2.app"; res="$app/Contents/Resources"
	mkdir -p "$app/Contents/MacOS" "$res" "$root/baseq2"
	# Stamp the port release into the bundle: the plist's own 5.11 is upstream's.
	# awk, not PlistBuddy, so staging also runs on Linux.
	awk -v v="$version" '{ print }
		/CFBundleShortVersionString/ { getline; print "    <string>5.11-oldmac-" v "</string>"
			print "    <key>CFBundleVersion</key>"; print "    <string>" v "</string>" }' \
		"$bundle/Info.plist" > "$app/Contents/Info.plist"
	echo "[stage] bundle version: 5.11-oldmac-$version"
	cp "$top/MacOSX/Quake2.icns" "$res/"
	cp "$build/quake2" "$app/Contents/MacOS/"
	cp -a "$top/MacOSX/SDL.framework" "$app/Contents/MacOS/"
	chmod +x "$app/Contents/MacOS/quake2"
	# The arm64 member of the framework is sdl12-compat; it dlopen()s this SDL2
	# from beside the executable (docs/adr/0015). Inert elsewhere.
	if [ -f "$build/libSDL2-2.0.0.dylib" ]; then
		cp "$build/libSDL2-2.0.0.dylib" "$app/Contents/MacOS/"
		echo "[stage] staged libSDL2-2.0.0.dylib for the arm64 slice"
	fi
	# Shipped comment-stripped: the engine's command buffer is 8 KB and the
	# per-arch baseline plus per-machine overlay are appended back to back
	# (docs/adr/0007).
	for cfg in "$bundle"/autoexec-*.cfg; do
		sed -e 's,//.*,,' -e 's/[[:space:]]*$//' "$cfg" | grep -v '^[[:space:]]*$' > "$res/$(basename "$cfg")"
	done
	if [ -d "$top/yquake2/baseq2-extra/decals" ]; then
		mkdir -p "$res/hd-pak/decals"
		cp "$top/yquake2/baseq2-extra/decals/"*.tga "$res/hd-pak/decals/"
	fi
	# The engine looks for these beside its own executable first (Sys_ExeDir).
	cp "$build/ref_gl.so" "$app/Contents/MacOS/ref_gl.so"
	cp "$build/baseq2/game.so" "$app/Contents/MacOS/game.so"
	if [ -f "$build/q2ded" ]; then cp "$build/q2ded" "$app/Contents/MacOS/q2ded"; chmod +x "$app/Contents/MacOS/q2ded"; fi
}

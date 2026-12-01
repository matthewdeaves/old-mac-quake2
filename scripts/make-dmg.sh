#!/usr/bin/env bash
# Build the release .dmg: stage the fat build (stage-common.sh, as deploy.sh
# does), have a free Tiger G4 run hdiutil (Linux has none), fetch the image
# back, and verify the shipped binaries inside it byte for byte.
#
# usage: scripts/make-dmg.sh [version-label]
#   version-label: e.g. v2.1.0 (default: short HEAD hash)
#
# env: DMG_HOST  REQUIRED. The Mac that runs hdiutil: a free Tiger 10.4 G4,
#               never Lion (its UDIF will not mount on Panther) nor the G3
#               (flaky hardware flipped a byte once); docs/adr/0005.
#      SIGN_CMD  Signer for the staged image dir (default scripts/sign-bundle.sh, which
#               needs codesign); e.g. "scripts/arm64-lease.sh sign" on a Linux controller.
#      Q2_BUILD_DIR  Verified fat-runtime directory to package instead of
#               build/q2-fat (a documented config-only package); it must
#               contain quake2, ref_gl.so, baseq2/game.so and q2ded (all four end up
#               inside Quake2.app, Contents/MacOS).
#
# pre:   build/q2-fat present (scripts/build-fat.sh; built here if missing)
# post:  dist/Quake2-OldMac-<version>.dmg
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"
# shellcheck source=scripts/ssh-opts.sh
. "$REPO_ROOT/scripts/ssh-opts.sh"
# shellcheck source=scripts/stage-common.sh
. "$REPO_ROOT/scripts/stage-common.sh"

VERSION="${1:-$(git rev-parse --short HEAD)}"
# Packaging must run on a Tiger G4 (ADR 0005); only a human can pick which one.
DMG_HOST="${DMG_HOST:?set DMG_HOST to a free Tiger G4 alias (scripts/shared.sh fleet-hosts.sh --os <alias>; scripts/pick-bench-host.sh --status <alias>)}"

# Claim it for the whole packaging run: the same re-exec as bench.sh, compared
# against the target.
_PICK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pick-bench-host.sh"
if [ "${RETRO_BENCH_LOCK:-}" != "$DMG_HOST" ] && [ "${BENCH_NO_LOCK:-0}" != 1 ] && [ -x "$_PICK" ]; then
	export RETRO_BENCH_LOCK="$DMG_HOST" DMG_HOST
	exec "$_PICK" --run "$DMG_HOST" "make-dmg" -- "$0" "$@"
fi
VOLNAME="Quake2 OldMac $VERSION"
OUT="$REPO_ROOT/dist/Quake2-OldMac-$VERSION.dmg"

BUILD_DIR="${Q2_BUILD_DIR:-$REPO_ROOT/build/q2-fat}"
if [ ! -f "$BUILD_DIR/quake2" ]; then
  [ -z "${Q2_BUILD_DIR:-}" ] || {
    echo "[make-dmg] Q2_BUILD_DIR lacks quake2: $BUILD_DIR" >&2
    exit 1
  }
  echo "[make-dmg] build/q2-fat missing — building it"
  scripts/build-fat.sh
fi
for required in quake2 ref_gl.so baseq2/game.so q2ded; do
  [ -f "$BUILD_DIR/$required" ] || {
    echo "[make-dmg] missing required runtime file: $BUILD_DIR/$required" >&2
    exit 1
  }
done
# Sanity: require the numeric Mach headers, not file(1)'s variable PPC names
# or modern lipo's incomplete PowerPC listing.
ARCHS=$("$REPO_ROOT/scripts/macho-archs.sh" "$BUILD_DIR/quake2")
for a in ppc750 ppc7400 ppc970 i386 x86_64; do
  case " $ARCHS " in
    *" $a "*) ;;
    *) echo "[make-dmg] $BUILD_DIR/quake2 is missing the $a slice (got: ${ARCHS:-none}), run scripts/build-fat.sh" >&2; exit 1;;
  esac
done
# arm64 is REPORTED, not asserted. It cannot be cross-built on a mini, so
# requiring it would make a release impossible from the normal build path, and
# its absence is a Rosetta 2 downgrade rather than a fault. Reporting it is the
# point: a release must never be quietly short a slice. docs/adr/0015.
case " $ARCHS " in
  *" arm64 "*) echo "[make-dmg] arm64 slice present: native on Apple Silicon" ;;
  *)           echo "[make-dmg] NO arm64 slice: Apple Silicon will use Rosetta 2" ;;
esac

# ---- stage the disk-image contents (same layout as deploy.sh) ------------
STAGE=$(mktemp -d -t q2-dmg.XXXXXX)
# Expanded now so a later reassignment cannot redirect the rm.
# shellcheck disable=SC2064
trap "rm -rf '$STAGE'" EXIT
IMG="$STAGE/img"                       # becomes the .dmg root
echo "[make-dmg] stage Quake2.app"
# $VERSION is the label the DMG is named after, so bundle and image cannot disagree.
stage_bundle "$BUILD_DIR" "$IMG" "$VERSION"
case " $ARCHS " in
  *" arm64 "*)
    [ -f "$BUILD_DIR/libSDL2-2.0.0.dylib" ] || {
      echo "[make-dmg] FATAL: arm64 slice present but libSDL2-2.0.0.dylib is missing; native Apple Silicon launch would fail" >&2
      exit 1
    } ;;
esac

# ---- self-fix launcher for a manual (non-deploy-dmg.sh) install ----------
# A manual (browser-downloaded) install never runs deploy-dmg.sh, so the bundle
# stays quarantined and Gatekeeper blocks it (issues #34/#35). Ship the same
# canonical script and a launcher that runs it from wherever the files landed.
cp "$REPO_ROOT/scripts/bundle/Fix-Launch-Problems.command" "$IMG/Fix Launch Problems.command"
chmod +x "$IMG/Fix Launch Problems.command"

# User-facing README inside the image.
sed "s/@VERSION@/$VERSION/" "$REPO_ROOT/scripts/bundle/dmg-README.txt" > "$IMG/README.txt"


# ---- build the .dmg on a Mac, with END-TO-END content verification -------
# `hdiutil verify` checks only the container's own checksum, so a byte flipped
# on the way in (docs/mistakes/build-packaging-deploy.md, "DMG byte-flip") still
# passes. Mount the finished image, md5 the shipped binaries inside it against
# the staged copies, retry, and fail loudly if it cannot be made clean.
REMOTE="/tmp/q2-dmg-$VERSION"
# rsync 2.x (Panther) needs --protocol=29, same as deploy.sh.
RSYNC_EXTRA=""
# shellcheck disable=SC2086 # SSH_OPTS is a word list
case "$(ssh $SSH_OPTS "$DMG_HOST" 'rsync --version 2>/dev/null | head -1')" in
  *"version 2."*) RSYNC_EXTRA="--protocol=29" ;;
esac

# The binaries whose bytes are asserted end to end; the staged copies are the source.
VERIFY_FILES="Quake2/Quake2.app/Contents/MacOS/quake2 Quake2/Quake2.app/Contents/MacOS/ref_gl.so Quake2/Quake2.app/Contents/MacOS/game.so Quake2/Quake2.app/Contents/MacOS/q2ded"
# Ad-hoc code-sign the staged bundle before SRC_SUMS, so the byte verification
# hashes what ships (and not on DMG_HOST: a Tiger G4 has no codesign).
# SIGN_CMD names another signer when this controller has no codesign: a Linux one
# signs through the leased Apple Silicon VM (scripts/arm64-lease.sh sign).
read -r -a SIGN_WORDS <<<"${SIGN_CMD:-$REPO_ROOT/scripts/sign-bundle.sh}"
"${SIGN_WORDS[@]}" "$IMG"

# ---- one folder to drag, plus the README, in the image window -------------
# Everything is already signed above; this only moves files and adds text, all
# outside Quake2.app. Window shows: Quake2/ (the whole game) and README.txt.
PKG="$STAGE/pkg"
mkdir -p "$PKG/Quake2"
( cd "$IMG" && for f in *; do mv "$f" "$PKG/Quake2/"; done )
cp "$REPO_ROOT/docs/CONTROLS.md" "$PKG/Quake2/CONTROLS.txt"
# No loose Mach-O outside the signed app: a quarantined one gets its own Gatekeeper
# check when dlopen()ed ("Apple could not verify ref_gl.so is free of malware").
while IFS= read -r -d '' f; do
  magic=$(od -An -tx1 -N4 "$f" | tr -d ' \n')
  case "$magic" in
    cafebabe|feedface|feedfacf|cefaedfe|cffaedfe|bebafeca)
      echo "[make-dmg] FATAL: loose Mach-O outside Quake2.app: ${f#"$PKG"/}" >&2; exit 1 ;;
  esac
done < <(find "$PKG" -type f -not -path "$PKG/Quake2/Quake2.app/*" -print0)
echo "[make-dmg] no loose Mach-O outside Quake2.app"
cat > "$PKG/Quake2/baseq2/PUT YOUR QUAKE II FILES HERE.txt" <<'NOTE'
Put your own Quake II files in this folder (baseq2):
  pak0.pak   (required; from your retail copy: Steam, GOG or the CD)
  pak1.pak, pak2.pak   (the 3.20 patch, if you have it)
  players/   (the whole players folder from your retail baseq2, for player models)
  video/     (optional, cinematics)
Names are lowercase as shown.
NOTE
cp "$PKG/Quake2/README.txt" "$PKG/README.txt"
IMG="$PKG"

SRC_SUMS=$(cd "$IMG" && for f in $VERIFY_FILES; do \
             printf '%s  %s\n' "$(md5_of "$f")" "$f"; done)

mkdir -p "$REPO_ROOT/dist"

attempt=0; verified=no
while [ "$attempt" -lt 3 ]; do
  attempt=$((attempt + 1))
  echo "[make-dmg] attempt $attempt/3: ship staged image to $DMG_HOST and run hdiutil"
  ssh $SSH_OPTS "$DMG_HOST" "rm -rf '$REMOTE' && mkdir -p '$REMOTE'"
  rsync -a $RSYNC_EXTRA -e "ssh $SSH_OPTS" "$IMG/" "$DMG_HOST:$REMOTE/img/"
  # UDZO = zlib-compressed read-only image; widest compatibility incl. Panther.
  # HFS+ on an Apple Partition Map (-layout SPUD), never APFS/GPT: old-mac-build-host standard.
  ssh $SSH_OPTS "$DMG_HOST" "rm -f '$REMOTE/out.dmg' && \
    hdiutil create -volname '$VOLNAME' -srcfolder '$REMOTE/img' \
      -ov -format UDZO -fs HFS+ -layout SPUD '$REMOTE/out.dmg' && \
    hdiutil verify '$REMOTE/out.dmg' >/dev/null"

  # Attach without -mountpoint (Tiger's hdiutil lacks it); the mount point and the
  # device are read from the attach output and detach goes by device.
  # The file list is hardcoded in the remote script: ssh args
  # are word-split by the remote shell. Keep it in step with $VERIFY_FILES.
  if ! DMG_SUMS=$(ssh $SSH_OPTS "$DMG_HOST" bash -s "$REMOTE" <<'REMOTE_EOF'
REM="$1"
OUT=$(hdiutil attach -nobrowse -readonly "$REM/out.dmg" 2>/dev/null) || exit 7
DEV=$(echo "$OUT" | awk 'NR==1 {print $1}')
MP=$(echo "$OUT" | sed -n 's|^.*[[:space:]]\(/Volumes/.*\)$|\1|p' | tail -n 1)
[ -n "$DEV" ] && [ -n "$MP" ] || exit 7
for f in Quake2/Quake2.app/Contents/MacOS/quake2 Quake2/Quake2.app/Contents/MacOS/ref_gl.so Quake2/Quake2.app/Contents/MacOS/game.so Quake2/Quake2.app/Contents/MacOS/q2ded; do
  printf '%s  %s\n' "$(md5 "$MP/$f" 2>/dev/null | awk '{print $NF}')" "$f"
done
hdiutil detach "$DEV" >/dev/null 2>&1 || hdiutil detach -force "$DEV" >/dev/null 2>&1 || true
REMOTE_EOF
); then
    echo "[make-dmg] WARNING: could not mount or hash the image on $DMG_HOST (attempt $attempt)" >&2
    DMG_SUMS=""
  fi
  if [ "$DMG_SUMS" = "$SRC_SUMS" ]; then verified=yes; break; fi
  echo "[make-dmg] WARNING: DMG contents differ from source (attempt $attempt) — retrying" >&2
  echo "--- source ---"; echo "$SRC_SUMS"
  echo "--- in dmg ---"; echo "$DMG_SUMS"
done

[ "$verified" = yes ] || {
  echo "[make-dmg] FATAL: could not produce an uncorrupted DMG after $attempt attempts on $DMG_HOST." >&2
  echo "           The build host may have a failing disk/RAM. Try a different DMG_HOST." >&2
  exit 1
}
echo "[make-dmg] verified: quake2 / ref_gl.so / game.so / q2ded inside the DMG match source byte-for-byte"

# Fetch, then verify scp didn't corrupt the container either.
scp $SSH_OPTS -q "$DMG_HOST:$REMOTE/out.dmg" "$OUT"
RMT_DMG_MD5=$(ssh $SSH_OPTS "$DMG_HOST" "md5 '$REMOTE/out.dmg' | awk '{print \$NF}'")
LCL_DMG_MD5=$(md5_of "$OUT")
[ "$RMT_DMG_MD5" = "$LCL_DMG_MD5" ] || {
  echo "[make-dmg] FATAL: scp corrupted $OUT ($RMT_DMG_MD5 != $LCL_DMG_MD5)" >&2; exit 1; }
ssh $SSH_OPTS "$DMG_HOST" "rm -rf '$REMOTE'" 2>/dev/null || true

# Controls gate: the DMG must ship working keyboard and mouse defaults
# (old-mac-build-host docs/controls-gate.md; spec: controls.tsv). A failure
# leaves no published DMG: the image is removed.
if ! "$REPO_ROOT/scripts/check-controls.sh" "$OUT" "$REPO_ROOT/controls.tsv"; then
  echo "[make-dmg] FATAL: controls gate failed for $OUT; removing it" >&2
  rm -f "$OUT"; exit 1
fi

# Notarisation precheck (old-mac-build-host docs/notarization.md). A FAIL does not stop an
# ad-hoc Classic-Mac DMG, but it is loud, saved beside the DMG, and the release draft must
# attach it and say "not notarisable as is: notary-precheck FAIL, see attached"; such a
# draft is never handed to PlayBook. Needs 7z: runs in `oldmac-tools:local` when 7z is absent.
PRECHECK_TXT="${OUT%.dmg}.notary-precheck.txt"
if command -v 7zz >/dev/null 2>&1 || command -v 7z >/dev/null 2>&1 || command -v 7za >/dev/null 2>&1; then
  PRE=("$REPO_ROOT/scripts/notary-precheck.sh" "$OUT")
elif command -v docker >/dev/null 2>&1; then
  BH="$(cd "${OLDMAC_BUILDHOST_REPO:-$REPO_ROOT/../old-mac-build-host}" && pwd)"
  PRE=(docker run --rm --init -v "$REPO_ROOT:$REPO_ROOT" -v "$BH:$BH:ro" -e "OLDMAC_BUILDHOST_REPO=$BH" -w "$REPO_ROOT" oldmac-tools:local "$REPO_ROOT/scripts/notary-precheck.sh" "$OUT")
else
  PRE=()
  echo "[make-dmg] WARNING: no 7z and no docker: notary-precheck NOT run; run scripts/notary-precheck.sh in oldmac-tools:local before any draft" >&2
fi
if [ "${#PRE[@]}" -gt 0 ]; then
  if "${PRE[@]}" > "$PRECHECK_TXT" 2>&1; then
    echo "[make-dmg] notary-precheck PASS (saved $PRECHECK_TXT)"
  else
    cat "$PRECHECK_TXT" >&2
    echo "[make-dmg] ************************************************************" >&2
    echo "[make-dmg] notary-precheck FAIL: not notarisable as is (ad-hoc Classic-Mac DMG only)." >&2
    echo "[make-dmg] Attach $PRECHECK_TXT to the draft (gh release upload) and say so in the body;" >&2
    echo "[make-dmg] never hand this draft to PlayBook. docs/RELEASE.md." >&2
    echo "[make-dmg] ************************************************************" >&2
  fi
fi
echo "[make-dmg] OK — $OUT (contents verified byte-identical to source)"
ls -lh "$OUT"

# Candidate retention is deliberate. A newly packaged image may still fail a
# machine or human gate even after content verification, so packaging must not
# delete the previously tested rollback artifact. Release cleanup is a separate
# explicit action after acceptance, never a side effect of make-dmg.sh.

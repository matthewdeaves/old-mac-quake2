#!/usr/bin/env bash
# Dev install: stage the fat build (build/q2-fat) like the release DMG does
# (stage-common.sh) and publish it at /Applications/Quake2 on one host. A fresh
# host gets a full install; an existing one gets only its runtime swapped, with
# baseq2 game data left in place (#72). Releases go out as a DMG instead:
# make-dmg.sh then deploy-dmg.sh. Layout: docs/DEPLOY.md.
#
# Usage: scripts/deploy.sh <target>

set -euo pipefail

TARGET="${1:?usage: $0 <alias>}"

# Claim the machine for the whole run by re-exec under the picker (see
# bench.sh for why a trap here would not do). RETRO_BENCH_LOCK is compared
# against the target, not tested for emptiness; BENCH_NO_LOCK=1
# skips the claim when debugging the picker itself.
_PICK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pick-bench-host.sh"
if [ "${RETRO_BENCH_LOCK:-}" != "$TARGET" ] && [ "${BENCH_NO_LOCK:-0}" != 1 ] && [ -x "$_PICK" ]; then
	export RETRO_BENCH_LOCK="$TARGET"
	exec "$_PICK" --run "$TARGET" "deploy" -- "$0" "$@"
fi
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/ssh-opts.sh
. "$REPO_ROOT/scripts/ssh-opts.sh"
# shellcheck source=scripts/stage-common.sh
. "$REPO_ROOT/scripts/stage-common.sh"

FLEET="$("$REPO_ROOT/scripts/shared.sh" fleet-hosts.sh)"
case "$TARGET" in
  qemu-*) ;;
  *) printf '%s\n' "$FLEET" | grep -qxF -- "$TARGET" || { echo "unknown target: $TARGET (not in the fleet table)" >&2; exit 2; } ;;
esac
HOST="$TARGET"
# rsync 2.x (Panther) needs --protocol=29; newer ones speak it natively.
RSYNC_EXTRA=""
# shellcheck disable=SC2086 # SSH_OPTS is a word list
case "$(ssh $SSH_OPTS "$HOST" 'rsync --version 2>/dev/null | head -1')" in
  *"version 2.5"*) RSYNC_EXTRA="--protocol=29" ;;
esac
# Legacy game data, copied only when ~/quake2-play/baseq2 is absent: the first
# of these that exists on the host.
GAME_DATA_DIRS='Desktop/Quake 2/baseq2|Games/Quake 2/baseq2|Desktop/quake2/baseq2'

BUILD_DIR="$REPO_ROOT/build/q2-fat"
if [ ! -d "$BUILD_DIR" ] || [ ! -f "$BUILD_DIR/quake2" ]; then
  echo "deploy.sh: build/q2-fat not found — run scripts/build-fat.sh first" >&2
  exit 1
fi

if ssh $SSH_OPTS "$HOST" '[ ! -e /Applications/Quake2 ] && [ ! -L /Applications/Quake2 ]'; then
  OCCUPIED=no
else
  OCCUPIED=yes
  echo "[deploy $HOST] /Applications/Quake2 already exists — upgrading the runtime in place (#72)"
fi

# Stage layout locally, then rsync. Using a temp dir means we can ship
# symlinks to SDL.framework slices cleanly without rsync flattening
# them on the way out.
STAGE=$(mktemp -d -t q2-deploy.XXXXXX)
REMOTE_STAGE=""
cleanup_deploy() {
  rm -rf "$STAGE"
  if [ -n "$REMOTE_STAGE" ]; then
    ssh $SSH_OPTS "$HOST" "rm -rf '$REMOTE_STAGE'; rm -f .q2-clear-launch-quarantine.sh" >/dev/null 2>&1 || true
  fi
}
trap cleanup_deploy EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

echo "[deploy] stage Quake2.app bundle"
# The label is the git describe of this checkout unless the caller names one.
Q2_PORT_VERSION="${Q2_PORT_VERSION:-$(git -C "$REPO_ROOT" describe --tags --always --dirty 2>/dev/null || echo unknown)}"
stage_bundle "$BUILD_DIR" "$STAGE" "$Q2_PORT_VERSION"

REMOTE_DEST="/Applications/Quake2"
REMOTE_STAGE="/Applications/.Quake2.stage.$$"
case "$REMOTE_STAGE" in
  /Applications/.Quake2.stage.[0-9]*) ;;
  *) echo "[deploy] unsafe staging path: $REMOTE_STAGE" >&2; exit 3 ;;
esac

if [ "$OCCUPIED" = no ]; then
  echo "[deploy] prepare $HOST:$REMOTE_STAGE"
  ssh $SSH_OPTS "$HOST" "set -e
    DEST='$REMOTE_DEST'
    STAGE='$REMOTE_STAGE'
    LEGACY=
    OLDIFS=\$IFS; IFS='|'
    for d in '$GAME_DATA_DIRS'; do [ -d \"\$HOME/\$d\" ] && { LEGACY=\"\$HOME/\$d\"; break; }; done
    IFS=\$OLDIFS
    [ ! -e \"\$DEST\" ] && [ ! -L \"\$DEST\" ] || { echo 'REFUSE: /Applications/Quake2 already exists' >&2; exit 10; }
    [ ! -e \"\$STAGE\" ] && [ ! -L \"\$STAGE\" ] || { echo 'REFUSE: staging path exists' >&2; exit 11; }
    mkdir \"\$STAGE\"
    if [ -d \"\$HOME/quake2-play/baseq2\" ]; then
      ditto \"\$HOME/quake2-play/baseq2\" \"\$STAGE/baseq2\"
      echo '[deploy] copied ~/quake2-play/baseq2; source left untouched'
    elif [ -n \"\$LEGACY\" ]; then
      ditto \"\$LEGACY\" \"\$STAGE/baseq2\"
      echo '[deploy] copied the host legacy baseq2; source left untouched'
    else
      mkdir \"\$STAGE/baseq2\"
    fi
    rm -f \"\$STAGE/baseq2/autoexec.cfg\""
else
  # #72: DEST is occupied. Its baseq2 game data stays where it is, and only
  # the runtime is swapped at publish time, so stage nothing but the runtime.
  echo "[deploy] prepare $HOST:$REMOTE_STAGE (occupied — game data comes from the live install, #72)"
  ssh $SSH_OPTS "$HOST" "set -e
    STAGE='$REMOTE_STAGE'
    [ ! -e \"\$STAGE\" ] && [ ! -L \"\$STAGE\" ] || { echo 'REFUSE: staging path exists' >&2; exit 11; }
    mkdir \"\$STAGE\"
    mkdir \"\$STAGE/baseq2\""
fi

# Transfer only the owned runtime products. --delete is scoped to the staged app
# bundle, never the destination root or copied game data.
rsync -av --partial --checksum --delete $RSYNC_EXTRA \
  -e "ssh $SSH_OPTS" \
  "$STAGE/Quake2.app/" "$HOST:$REMOTE_STAGE/Quake2.app/" | tail -8
for rel in ref_gl.so baseq2/game.so q2ded; do   # legacy loose copies; stage_bundle puts them in the app now
  [ -f "$STAGE/$rel" ] || continue
  rsync -a --partial --checksum $RSYNC_EXTRA \
    -e "ssh $SSH_OPTS" \
    "$STAGE/$rel" "$HOST:$REMOTE_STAGE/$rel"
done

# Overlay the canonical controller game data when present, while retaining all
# other copied legacy content such as saves, mods, video and custom assets.
# #72: skipped when occupied; the live install keeps its own game data.
if [ "$OCCUPIED" = yes ]; then
  :
elif [ -f "$REPO_ROOT/.game-data/baseq2/pak0.pak" ]; then
  ssh $SSH_OPTS "$HOST" "cd '$REMOTE_STAGE/baseq2' && find . -maxdepth 1 -name 'pak*.pak' -type l -delete 2>/dev/null; true"
  rsync -av --partial --checksum $RSYNC_EXTRA \
    -e "ssh $SSH_OPTS" \
    "$REPO_ROOT/.game-data/baseq2/pak0.pak" \
    "$REPO_ROOT/.game-data/baseq2/pak1.pak" \
    "$REPO_ROOT/.game-data/baseq2/pak2.pak" \
    "$HOST:$REMOTE_STAGE/baseq2/" | tail -5
  if [ -d "$REPO_ROOT/.game-data/baseq2/players" ]; then
    rsync -a --partial --checksum $RSYNC_EXTRA \
      -e "ssh $SSH_OPTS" \
      "$REPO_ROOT/.game-data/baseq2/players/" \
      "$HOST:$REMOTE_STAGE/baseq2/players/" | tail -3
  fi
elif [ "$(ssh $SSH_OPTS "$HOST" "[ -f '$REMOTE_STAGE/baseq2/pak0.pak' ] && echo yes || echo no")" != yes ]; then
  echo "deploy.sh: no game data copied on $HOST and none in .game-data/" >&2
  echo "  populate .game-data/baseq2 or the host's legacy install first" >&2
  exit 1
fi

ssh $SSH_OPTS "$HOST" "rm -f '$REMOTE_STAGE/baseq2/autoexec.cfg'; test ! -e '$REMOTE_STAGE/baseq2/autoexec.cfg'"

verify_staged_files() {
  local rel want got out="" lines
  for rel in "$@"; do out="$out$rel "; done
  lines=$(ssh $SSH_OPTS "$HOST" "cd '$REMOTE_STAGE' && for f in $out; do echo \"\$f \$(md5 -q \"\$f\" 2>/dev/null)\"; done")
  for rel in "$@"; do
    want=$(md5_of "$STAGE/$rel")
    got=$(printf '%s\n' "$lines" | awk -v f="$rel" '$1 == f {print $2}')
    [ "$want" = "$got" ] || {
      echo "[deploy] FATAL: staged $rel differs from local bytes ($want != $got)" >&2
      exit 7
    }
  done
}
verify_staged_files Quake2.app/Contents/MacOS/quake2 Quake2.app/Contents/MacOS/ref_gl.so Quake2.app/Contents/MacOS/game.so
[ ! -f "$STAGE/Quake2.app/Contents/MacOS/q2ded" ] || verify_staged_files Quake2.app/Contents/MacOS/q2ded
echo "[deploy] staged runtime binaries match the local build byte-for-byte"

# clear-launch-quarantine.sh runs on the host, so it needs a real local file to copy.
CLQ_LOCAL="$("$REPO_ROOT/scripts/shared.sh" --resolve clear-launch-quarantine.sh)"
scp $SSH_OPTS -pq "$CLQ_LOCAL" "$HOST:.q2-clear-launch-quarantine.sh"
ssh $SSH_OPTS "$HOST" "set -e
  STAGE='$REMOTE_STAGE'
  chmod +x \"\$STAGE/Quake2.app/Contents/MacOS/quake2\" 2>/dev/null
  sh \"\$HOME/.q2-clear-launch-quarantine.sh\" \"\$STAGE/Quake2.app\"
  rm -f \"\$HOME/.q2-clear-launch-quarantine.sh\""

if [ "$OCCUPIED" = no ]; then
  ssh $SSH_OPTS "$HOST" "set -e
    DEST='$REMOTE_DEST'
    STAGE='$REMOTE_STAGE'
    [ ! -e \"\$DEST\" ] && [ ! -L \"\$DEST\" ] || { echo 'REFUSE: destination appeared during staging' >&2; exit 10; }
    mv \"\$STAGE\" \"\$DEST\"
    touch \"\$DEST/Quake2.app\" \"\$DEST\" 2>/dev/null || true"
else
  # Occupied: replace only the runtime this script owns, fix forward (no
  # copy kept), and leave baseq2's game data and every other file alone. The
  # stage is on the same volume, so each move is a rename.
  ssh $SSH_OPTS "$HOST" "set -e
    DEST='$REMOTE_DEST'
    STAGE='$REMOTE_STAGE'
    for rel in Quake2.app ref_gl.so q2ded baseq2/game.so; do
      [ -e \"\$STAGE/\$rel\" ] || continue
      rm -rf \"\$DEST/\$rel\"
      mv \"\$STAGE/\$rel\" \"\$DEST/\$rel\"
    done
    rm -rf \"\$STAGE\"
    touch \"\$DEST/Quake2.app\" \"\$DEST\" 2>/dev/null || true"
  echo "[deploy] upgraded in place; game data untouched, no rollback kept"
fi
REMOTE_STAGE=""

LOCAL_BIN_MD5=$(md5_of "$BUILD_DIR/quake2")
REMOTE_BIN_MD5=$(ssh $SSH_OPTS "$HOST" "md5 -q '$REMOTE_DEST/Quake2.app/Contents/MacOS/quake2' 2>/dev/null")
[ "$LOCAL_BIN_MD5" = "$REMOTE_BIN_MD5" ] || {
  echo "[deploy] FATAL: published binary md5 mismatch ($LOCAL_BIN_MD5 != $REMOTE_BIN_MD5)" >&2
  exit 7
}

echo "[deploy] OK on $HOST at $REMOTE_DEST"
ssh $SSH_OPTS "$HOST" "ls -la '$REMOTE_DEST' | head -10"

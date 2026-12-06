#!/usr/bin/env bash
# Run from WSL. Uses the Windows OpenSSH client so the Windows keys and known_hosts apply.
#   scripts/mac.sh sync            copy the source tree to the Mac
#   scripts/mac.sh run '<cmd>'     run a command on the Mac
#   scripts/mac.sh fetch <remote> <local>   copy one file back from the Mac
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Machine-specific settings (not committed): MAC_TARGET=user@host, MAC_HOST_ALIAS=known_hosts name.
# See scripts/mac.env.example.
if [[ -f "$ROOT/scripts/mac.env" ]]; then source "$ROOT/scripts/mac.env"; fi
: "${MAC_TARGET:?Set MAC_TARGET in scripts/mac.env}"

SSH=/mnt/c/Windows/System32/OpenSSH/ssh.exe
HOST_OPTS=(-o BatchMode=yes -o ConnectTimeout=8)
[[ -n "${MAC_HOST_ALIAS:-}" ]] && HOST_OPTS+=(-o "HostKeyAlias=$MAC_HOST_ALIAS")
TARGET="$MAC_TARGET"
REMOTE_DIR='~/Projects/NearbyChess'

case "${1:-}" in
  sync)
    tar -C "$ROOT" --exclude=./.git --exclude='./build-*' --exclude='*.xcarchive' -czf - . \
      | "$SSH" "${HOST_OPTS[@]}" "$TARGET" "mkdir -p $REMOTE_DIR && rm -rf $REMOTE_DIR/Sources $REMOTE_DIR/Engine && tar -xzf - -C $REMOTE_DIR && echo SYNC_OK"
    ;;
  run)
    shift
    "$SSH" "${HOST_OPTS[@]}" "$TARGET" "cd $REMOTE_DIR && $*"
    ;;
  fetch)
    "$SSH" "${HOST_OPTS[@]}" "$TARGET" "cat $2" > "$3"
    ;;
  *)
    echo "usage: $0 sync | run '<cmd>' | fetch <remote> <local>" >&2
    exit 2
    ;;
esac

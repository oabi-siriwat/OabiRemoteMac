#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_PATH="${1:-$ROOT_DIR/dist/Oabi Remote.app}"
DMG_PATH="${2:-$ROOT_DIR/dist/Oabi_Remote.dmg}"
VOLUME_NAME="${VOLUME_NAME:-Oabi Remote}"

if [[ ! -d "$APP_PATH" ]]; then
  echo "App not found at: $APP_PATH" >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

cp -R "$APP_PATH" "$TMP_DIR/"
ln -s /Applications "$TMP_DIR/Applications"

# hdiutil sometimes fails with "Resource busy" on CI runners; try a few times.
for attempt in 1 2 3 4 5; do
  if hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$TMP_DIR" \
    -ov -format UDZO \
    "$DMG_PATH"; then
    break
  fi
  if [[ "$attempt" == 5 ]]; then exit 1; fi
  echo "hdiutil failed (attempt $attempt), retrying..." >&2
  sleep $((attempt * 5))
done

echo "Created DMG at: $DMG_PATH"

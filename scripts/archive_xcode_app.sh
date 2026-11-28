#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/OabiRemote.xcodeproj"
SCHEME="${SCHEME:-OabiRemoteApp}"
DESTINATION="${DESTINATION:-generic/platform=macOS}"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT_DIR/dist/OabiRemote.xcarchive}"
ALLOW_PROVISIONING_UPDATES="${ALLOW_PROVISIONING_UPDATES:-0}"

"$ROOT_DIR/scripts/generate_xcode_project.sh"

cd "$ROOT_DIR"

ARGS=(
  -project "$PROJECT_PATH"
  -scheme "$SCHEME"
  -destination "$DESTINATION"
  -archivePath "$ARCHIVE_PATH"
  archive
)

if [[ "$ALLOW_PROVISIONING_UPDATES" == "1" ]]; then
  : "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple Developer Team ID}"
  ARGS+=(-allowProvisioningUpdates DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
else
  ARGS+=(CODE_SIGNING_ALLOWED=NO)
fi

xcodebuild "${ARGS[@]}"

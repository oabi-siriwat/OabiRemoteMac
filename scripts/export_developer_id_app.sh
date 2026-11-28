#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/OabiRemote.xcodeproj"
SCHEME="${SCHEME:-OabiRemoteApp}"
DESTINATION="${DESTINATION:-generic/platform=macOS}"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT_DIR/dist/OabiRemote-DeveloperID.xcarchive}"
EXPORT_PATH="${EXPORT_PATH:-$ROOT_DIR/dist/developer-id-export}"
EXPORT_OPTIONS_PLIST="${EXPORT_OPTIONS_PLIST:-$ROOT_DIR/XcodeSupport/DeveloperIDExportOptions.plist}"

: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple Developer Team ID}"
: "${CODESIGN_IDENTITY:?Set CODESIGN_IDENTITY to your Developer ID Application certificate name}"

"$ROOT_DIR/scripts/generate_xcode_project.sh"
mkdir -p "$ROOT_DIR/dist"

cd "$ROOT_DIR"

xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -destination "$DESTINATION" \
  -archivePath "$ARCHIVE_PATH" \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$CODESIGN_IDENTITY" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" \
  archive

rm -rf "$EXPORT_PATH"
RESOLVED_EXPORT_OPTIONS="$(mktemp "$ROOT_DIR/dist/export-options.XXXXXXXX")"
trap 'rm -f "$RESOLVED_EXPORT_OPTIONS"' EXIT
cp "$EXPORT_OPTIONS_PLIST" "$RESOLVED_EXPORT_OPTIONS"
/usr/libexec/PlistBuddy -c "Delete :teamID" "$RESOLVED_EXPORT_OPTIONS" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :teamID string $DEVELOPMENT_TEAM" "$RESOLVED_EXPORT_OPTIONS"
xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$RESOLVED_EXPORT_OPTIONS"

echo "Developer ID export created at: $EXPORT_PATH"

#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Oabi Remote"
EXECUTABLE_NAME="OabiRemote"
APP_VERSION="${APP_VERSION:-1.0.1}"
APP_BUILD="${APP_BUILD:-1}"
APPCAST_URL="${APPCAST_URL:-}"
SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
APP_DIR="$ROOT_DIR/dist/${APP_NAME}.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"

ARCHITECTURES=(--arch arm64 --arch x86_64)
swift build "${ARCHITECTURES[@]}" -c release --product "$EXECUTABLE_NAME" \
  -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
  -Xlinker -headerpad_max_install_names
BUILD_DIR="$(swift build "${ARCHITECTURES[@]}" -c release --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$FRAMEWORKS_DIR"

cp "$BUILD_DIR/$EXECUTABLE_NAME" "$MACOS_DIR/$EXECUTABLE_NAME"

# NVDA wave files played for remote sound cues (browse/focus mode and others).
mkdir -p "$CONTENTS_DIR/Resources"
cp -R "$ROOT_DIR/Sources/OabiRemote/Sounds" "$CONTENTS_DIR/Resources/"
cp -R "$ROOT_DIR/XcodeSupport/Localization/." "$CONTENTS_DIR/Resources/"

SPARKLE="$BUILD_DIR/Sparkle.framework"
if [[ ! -d "$SPARKLE" ]]; then
  SPARKLE="$(find "$ROOT_DIR/.build/artifacts" -path '*/macos-arm64_x86_64/Sparkle.framework' -print -quit)"
fi
if [[ ! -d "$SPARKLE" ]]; then
  echo "Sparkle.framework was not found in the build or binary artifacts." >&2
  exit 1
fi
cp -R "$SPARKLE" "$FRAMEWORKS_DIR/"

# Ensure the relocated executable loads Sparkle from the app bundle.
if ! otool -l "$MACOS_DIR/$EXECUTABLE_NAME" | awk '
  /cmd LC_RPATH/ { rpath = 1; next }
  rpath && /path / {
    if ($2 == "@executable_path/../Frameworks") found = 1
    rpath = 0
  }
  END { exit !found }'
then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/$EXECUTABLE_NAME"
fi

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>OabiRemote</string>
    <key>CFBundleIdentifier</key>
    <string>net.oabi.oabiremote.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Oabi Remote</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>__APP_VERSION__</string>
    <key>CFBundleVersion</key>
    <string>__APP_BUILD__</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Oabi Remote uses accessibility features to capture keyboard input for remote control.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Oabi Remote uses the microphone for two-way voice when you turn it on.</string>
    <key>NSHumanReadableCopyright</key>
    <string>Oabi Remote</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

perl -0pi -e "s/__APP_VERSION__/${APP_VERSION}/g; s/__APP_BUILD__/${APP_BUILD}/g" "$CONTENTS_DIR/Info.plist"

if [[ -n "$APPCAST_URL" ]]; then
  /usr/libexec/PlistBuddy -c "Add :SUFeedURL string $APPCAST_URL" "$CONTENTS_DIR/Info.plist"
fi

if [[ -n "$SPARKLE_PUBLIC_ED_KEY" ]]; then
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_ED_KEY" "$CONTENTS_DIR/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool true" "$CONTENTS_DIR/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :SUAutomaticallyUpdate bool true" "$CONTENTS_DIR/Info.plist"
fi

touch "$CONTENTS_DIR/PkgInfo"
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

# The app's own certificate when CI has it (scripts/import_signing_cert.sh), else an ad-hoc signature.
APP_SIGN_IDENTITY="${APP_SIGN_IDENTITY:--}"
codesign --force --deep --sign "$APP_SIGN_IDENTITY" "$FRAMEWORKS_DIR/Sparkle.framework"
codesign --force --sign "$APP_SIGN_IDENTITY" --entitlements "$ROOT_DIR/XcodeSupport/OabiRemote.entitlements" "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"
if [[ "$APP_SIGN_IDENTITY" != "-" ]]; then
  # macOS ties the permissions to this requirement: it must name the certificate, not this one build.
  REQUIREMENT="$(codesign -d -r- "$APP_DIR" 2>&1)"
  echo "$REQUIREMENT"
  grep -q 'certificate' <<< "$REQUIREMENT"
  if grep -q 'cdhash' <<< "$REQUIREMENT"; then exit 1; fi
fi

echo "Created app bundle at: $APP_DIR"

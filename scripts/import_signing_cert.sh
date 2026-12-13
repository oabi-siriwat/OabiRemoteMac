#!/usr/bin/env bash
# Puts the app's own (self-signed) signing certificate in a temporary keychain on the CI runner and passes its
# identity on as APP_SIGN_IDENTITY. The same certificate in every version is what lets macOS keep the Accessibility,
# Input Monitoring and Microphone permissions after an update; an ad-hoc signature changes with every build.
set -euo pipefail

: "${MAC_SIGN_P12:?MAC_SIGN_P12 is required}"
: "${MAC_SIGN_PASSWORD:?MAC_SIGN_PASSWORD is required}"

KEYCHAIN="$RUNNER_TEMP/oabi-signing.keychain-db"
KEYCHAIN_PASSWORD="$(uuidgen)"
P12="$RUNNER_TEMP/oabi-signing.p12"
trap 'rm -f "$P12"' EXIT

printf '%s' "$MAC_SIGN_P12" | base64 --decode > "$P12"
security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security import "$P12" -k "$KEYCHAIN" -f pkcs12 -P "$MAC_SIGN_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
security list-keychains -d user -s "$KEYCHAIN" login.keychain-db

# The certificate is self-signed, so it is listed only without -v (valid identities only).
IDENTITY="$(security find-identity -p codesigning "$KEYCHAIN" | awk '/[0-9A-F]{40}/ { print $2; exit }')"
[[ -n "$IDENTITY" ]]
echo "APP_SIGN_IDENTITY=$IDENTITY" >> "$GITHUB_ENV"

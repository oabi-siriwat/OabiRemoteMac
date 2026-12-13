# Build and release on GitHub Actions

The **Build macOS app** workflow runs on push or manual dispatch. It uses `macos-15` and Xcode 16.4 to build SwiftPM targets, run XCTest, package a universal app and upload `Oabi_Remote.zip`. The ZIP contains `Oabi Remote.app`.

The **Release** workflow runs for a tag such as `v1.0.1` or a manual dispatch with that version. It builds `Oabi_Remote.dmg`, publishes it to the repository’s GitHub Releases, and commits the matching `appcast.xml` to `gh-pages`. Configure GitHub Pages for the root of the `gh-pages` branch. The workflow derives the feed and download URLs from the current repository.

Every version is signed with the same self-signed certificate (secrets `MAC_SIGN_P12`, base64, and `MAC_SIGN_PASSWORD`), so macOS keeps the Accessibility, Input Monitoring and Microphone permissions after an update. Keep a copy of the certificate outside the repository; a new certificate makes every user grant the permissions again.

For Developer ID signing, make the configured certificate available on the runner and set `CODESIGN_IDENTITY`. To notarize, also set `APPLE_ID`, `TEAM_ID`, and `APP_PASSWORD`.

For signed Sparkle updates, set repository variable `SPARKLE_PUBLIC_ED_KEY` and matching secret `SPARKLE_PRIVATE_ED_KEY`. Run `./scripts/generate_sparkle_keys.sh` to create keys for a new publisher. Keep the private key outside the repository and reuse the pair across releases so installed apps can verify later updates.

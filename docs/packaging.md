# Package Oabi Remote for macOS

Use macOS 14 or later and Xcode 16.4. SwiftPM packages the portable Opus sources with the app.

```bash
swift build
swift test
./scripts/build_app.sh
./scripts/build_dmg.sh
```

The build script creates an ad-hoc signed universal `dist/Oabi Remote.app` with the Sparkle framework, Oabi and NVDA sounds, and localized microphone prompt. The DMG script creates `dist/Oabi_Remote.dmg`.

To build from Xcode, open `OabiRemote.xcodeproj` and use the `OabiRemoteApp` scheme. If you change `project.yml`, run `./scripts/generate_xcode_project.sh` with XcodeGen 2.45.3 or newer. The helper scripts can build or archive without a signing team.

To sign for distribution, set your own `CODESIGN_IDENTITY` and run `./scripts/sign_app.sh`. The notarization script uses `APPLE_ID`, `TEAM_ID`, and `APP_PASSWORD`. The Xcode export script accepts your `DEVELOPMENT_TEAM` and `CODESIGN_IDENTITY` and exports the archive to `dist/developer-id-export`.

To configure Sparkle, build with `APPCAST_URL` and `SPARKLE_PUBLIC_ED_KEY`. Set these as Xcode build settings when building from the project. Use `APP_VERSION` and `APP_BUILD` to override the SwiftPM bundle version.

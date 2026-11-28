# CLAUDE.md

Oabi Remote is a macOS 14+ controller for Windows NVDA. The application bundle is `Oabi Remote.app`, the bundle ID is `net.oabi.oabiremote.mac`, and the SwiftPM executable is `OabiRemote`. The app comes from VO NVDA Remote by Itsawat Banlawanich (Peetchy).

## Commands

```bash
swift build
swift test
swift test --filter OabiWireTests
swift run OabiRemote
swift run RelayProbe KEY [control|normal|mic|files|legacy]
swift run KeyCaptureProbe
./scripts/build_app.sh
./scripts/build_dmg.sh
./scripts/generate_xcode_project.sh
```

Use Xcode 16 / Swift 6. The universal app build targets arm64 and x86_64. Use the packaged app for macOS privacy prompts and Sparkle.

## Components

- `Sources/OabiRemote` contains SwiftUI views, keyboard calibration, Sparkle support, and WAV resources. `OabiText.swift` supplies Android’s English and Thai strings. The app uses Mac-specific translations for platform-specific controls.
- `RemoteSessionController` owns the session on the main actor. `NVDAProtocolTransport` owns the relay TLS connection on a serial queue. The relay runs at `oabi.net:6837`. A validated socket sends the NVDA v2 handshake as master and waits for `channel_joined`.
- `OabiWire.swift` handles PBKDF2 room identifiers, privacy intersection, AES-GCM layouts, RAS1, silence detection and jitter buffering. Only legacy uses the raw key as its channel. Never write connection keys, relay tokens or private packet contents to diagnostics.
- `OabiVoice.swift` owns each audio direction on a serial queue. The voice handshake uses TCP port 6838 and negotiates UDP for RAS1 audio. Mic capture requires the user’s explicit toggle. `Sources/COpus` vendors the portable floating-point Opus 1.5.2 source list used by the NVDA add-on, with no architecture-specific code linked.
- `OabiFileJobs` negotiates a single relay reservation and keeps UI state on the main actor. `OabiFileTransfer` performs cancellable HTTPS and authenticated record IO away from the UI. Incoming files are published under a unique name in Downloads after authentication.
- `MacRemoteCore.swift` contains the CGEvent tap, app-only interception, HID Caps Lock handling, modifier translation and accessibility bridges. Local chords defer candidate modifiers until the next key identifies their destination.

## CI and release

`.github/workflows/build.yml` builds, runs XCTest and uploads a universal app ZIP without creating a release. `.github/workflows/release.yml` publishes a versioned DMG and writes the repository-specific Sparkle appcast to `gh-pages`. Signing and notarization use the publisher’s own credentials. See [releases](docs/releases.md).

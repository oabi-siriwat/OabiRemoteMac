# Oabi Remote for Mac

[ภาษาไทย](README.th.md)

Use a Mac with VoiceOver or built-in text-to-speech to control a Windows PC running NVDA. Oabi Remote requires macOS 14 or later. It connects to the Oabi relay at `oabi.net:6837`.

Oabi Remote for Mac is a port of VO NVDA Remote by Itsawat Banlawanich (Peetchy), github.com/Peetchy/VoiceOverNVDARemote. Thank you for the original app and for permission to build on it.

## Open a downloaded build

1. Open `Oabi_Remote.dmg` or extract `Oabi_Remote.zip`, then move **Oabi Remote.app** to Applications.
2. Try to open the app from Applications. If Gatekeeper blocks an ad-hoc signed build from a source you trust, open **System Settings → Privacy & Security**, scroll down and choose **Open Anyway**.
3. Confirm that you want to open Oabi Remote. macOS remembers your choice for that copy. [Apple’s Gatekeeper instructions](https://support.apple.com/en-us/102445)

## Connect

1. On the PC, open the **Oabi Remote** NVDA add-on, choose to be controlled, and enter a connection key.
2. On the Mac, enter exactly the same key, including spaces. The limit is 128 UTF-8 bytes.
3. Choose **Connection type**, then **Connect**. Once the PC is present, choose **Control the computer**. Use the toggle hotkey or **Stop controlling** to return to the Mac.

| Connection type | What it allows |
| --- | --- |
| Normal connection | Keyboard, remote NVDA audio and clipboard. This is the default. |
| Connection with Both microphone and file transfer | Also allows two-way voice and file transfer when the PC allows them. |
| Connection with Microphone only | Also allows two-way voice when the PC allows it. |
| Connection with File transfer only | Also allows file transfer when the PC allows it. |
| Connection with old Remote | Use with plain NVDA Remote Access. Set its relay to `oabi.net` with port `6837` and enter the same key. |

Microphone capture starts off every time you connect or reconnect. Choose **Turn microphone on** and grant microphone access to transmit your voice. **Mute remote** stops remote NVDA audio and incoming voice. **Send clipboard** sends the Mac’s clipboard text. Clipboard text sent by the PC appears in the Mac clipboard.

Choose **Send file** to select one file up to 700 MB (734,003,200 bytes). The other side must accept. When the PC offers a file, choose **Yes** to save it under a unique name in Downloads. The file status shows progress and **Cancel file transfer** asks before stopping the job.

## Keyboard and VoiceOver

**App Only** captures keys while Oabi Remote has focus. **Whole Session** captures keys anywhere after you grant **Accessibility** access in System Settings. **Caps Lock** as an NVDA key in chords requires **Input Monitoring**. Choose **Insert** if your keyboard provides it, or choose **Caps Lock**. You can change the remote mapping of left and right modifiers in **Custom Keymap**.

**F12** is the default global control toggle. The other option is **Control+Command+backtick**. Use **Send F12** to send a plain F12 to Windows. The following shortcuts use the selected NVDA key and the physical **Option** key (Alt). While control is off, they work with Oabi Remote in focus.

| Shortcut | Action |
| --- | --- |
| NVDA+Option+Tab | Toggle control |
| NVDA+Option+M | Toggle microphone |
| NVDA+Option+F | Send a file |
| NVDA+Option+End | Send clipboard text |
| NVDA+Option+Home | Toggle remote mute |
| NVDA+Option+Forward Delete | Send Control+Alt+Delete |
| NVDA+Option+Page Down | Disconnect |

Choose **VoiceOver** or **TTS** under **Speech Output**. The app uses the Mac’s preferred language for its interface and announcements.

## Build and verification

On macOS with Xcode 16 and Swift 6:

```bash
swift build
swift test
./scripts/build_app.sh
./scripts/build_dmg.sh
```

The build workflow uses Xcode 16.4 on `macos-15` and uploads a ZIP of the universal app. The release workflow packages `Oabi_Remote.dmg` and publishes the Sparkle appcast on `gh-pages`. See [packaging](docs/packaging.md) and [releases](docs/releases.md).

The port was written on Windows without a macOS Swift toolchain. Swift compilation, XCTest, packaging and signing have yet to run on macOS. Live testing still needs a Mac and a Windows NVDA peer to verify VoiceOver and keyboard capture, microphone and playback, clipboard, transfer and cancellation, reconnect and key release, legacy mode, and Sparkle updates.

## Licenses and sounds

Oabi Remote is licensed under [GPL-2](LICENSE). The bundled NVDA wave files come from [NVDA’s source/waves](https://github.com/nvaccess/nvda/tree/master/source/waves), licensed under the GNU General Public License v2. The session cues come from the Oabi Remote NVDA add-on. The portable Opus 1.5.2 sources retain [Xiph.Org’s license](Sources/COpus/COPYING).

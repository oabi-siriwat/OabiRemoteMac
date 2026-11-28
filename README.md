# Oabi Remote for Mac

[ภาษาไทย](README.th.md)

Control a Windows computer that runs NVDA from your Mac. You hear the computer's NVDA through VoiceOver or the Mac's own voice. It works with the Oabi Remote NVDA add-on, and also with plain NVDA Remote. It connects only to the oabi.net server.

Oabi Remote for Mac is a port of VO NVDA Remote by Itsawat Banlawanich (Peetchy), github.com/Peetchy/VoiceOverNVDARemote. Thank you for the original app and for permission to build on it.

## Download

https://github.com/oabi-siriwat/OabiRemoteMac/releases/latest/download/OabiRemoteMac.zip

## What you need

- A Mac with macOS 14 (Sonoma) or later, Apple chip or Intel.
- On the Windows computer: NVDA with the Oabi Remote add-on, or plain NVDA Remote for "Connection with old Remote".

## Install and first start

1. Unzip OabiRemoteMac.zip and move Oabi Remote.app to the Applications folder.
2. Open the app. The app is not signed with an Apple certificate, so the first time macOS says it can't check the developer.
3. Open System Settings, Privacy & Security, go down to the message about Oabi Remote and choose Open Anyway, then confirm. macOS remembers this.

## Connect

1. On the Windows computer, in NVDA open Tools, Oabi Remote, Connect, choose "Allow this computer to be controlled" and enter a key.
2. On the Mac, enter the same key (up to 128 bytes; spaces count).
3. Choose the Connection type. Both computers should choose the same type.
4. Press Connect. When the other computer is in, press "Control the computer". Your keys now go to Windows. Press it again, or the toggle key, to come back to the Mac.

One key works for one pair only. If someone already uses the key, the app tells you to choose another key.

## Connection type

- Normal connection: control only (keys, NVDA speech, clipboard). This is the default.
- Connection with Both microphone and file transfer: control, plus talking through the microphone and sending files.
- Connection with Microphone only: control plus the microphone.
- Connection with File transfer only: control plus sending files.
- Connection with old Remote: for a Windows computer that doesn't have the Oabi Remote add-on but uses plain NVDA Remote. That computer must use the server oabi.net, port 6837, and the same key. Control only. The new connection types are safer, because the key itself is never sent to the server, so use "Connection with old Remote" only when you need it.

The microphone and file transfer work only when both computers allow them.

## Microphone, files and clipboard

- The microphone is always off when you connect. Turn it on yourself. The first time, macOS asks for permission to use the microphone.
- Send file: one file at a time, up to 700 MB. The other side is asked first. When Windows sends you a file, the app asks you; Yes saves it in your Downloads folder.
- Send clipboard sends the Mac's clipboard text to Windows. Text that Windows sends is put on the Mac's clipboard.
- Mute remote stops speaking what the Windows computer says.
- Send Control+Alt+Delete sends Control+Alt+Delete to Windows.

## Keys

The NVDA key can be Insert or Caps Lock (setting "NVDA key"). Option is Alt. These keys stay on the Mac and are not sent to Windows:

- NVDA+Option+Tab: control the computer / stop controlling
- NVDA+Option+M: microphone on or off
- NVDA+Option+F: send a file
- NVDA+Option+End: send clipboard
- NVDA+Option+Home: mute or unmute remote
- NVDA+Option+Delete (Forward Delete): send Control+Alt+Delete
- NVDA+Option+Page Down: disconnect

Toggle key: F12 (default) or Control+Command+backtick also switches control on and off. Use the "Send F12" button to send F12 to Windows.

Key capture: "App only" takes the keys only while the Oabi Remote window is in front. "Whole session" takes them everywhere, and needs Accessibility permission in System Settings. Using Caps Lock as the NVDA key together with other keys needs Input Monitoring permission. Custom Keymap sets which Windows key each Mac modifier key becomes (by default Command is Alt and Option is the Windows key).

## Speech

Choose VoiceOver or TTS (the Mac's voice) under Speech Output. The app is in Thai when the Mac's language is Thai.

## Not tested yet

This version was built and its automatic tests passed, but it has not yet been tried on a real Mac: VoiceOver, keys, microphone, files and updates still need testing. Please tell us what doesn't work.

## Licence

GPL-2 (see LICENSE). NVDA's sounds come from NVDA (GPL-2). The connection sounds come from the Oabi Remote NVDA add-on. Opus 1.5.2 is under the Xiph.Org licence.

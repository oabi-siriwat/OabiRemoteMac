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

## If the permissions stop working after an update

When you update from 1.0.4 or older, macOS may treat the new version as another app. Accessibility, Input Monitoring or Microphone can then look switched on although they don't work. This should happen only once, because every version from 1.0.5 on is signed the same way.

1. Open System Settings, Privacy & Security, Accessibility.
2. Select Oabi Remote and press the Remove button (minus).
3. Start control in Oabi Remote again and allow it when macOS asks. Do the same for Input Monitoring. For the microphone, switch Oabi Remote off and on again.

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

When you connect, the app says your connection type, for example "Connected with Normal connection", and the Windows computer's type when it joins, for example "Target connected with Normal connection, match", or "not match" when the two types differ.

## Microphone, files and clipboard

- The microphone is always off when you connect. Turn it on yourself. The first time, macOS asks for permission to use the microphone.
- Send file: one file at a time, up to 700 MB. The other side is asked first. When Windows sends you a file, the app asks you; Yes saves it in your Downloads folder. If you are controlling Windows at that moment, the app takes you back to the Mac, says so and comes to the front.
- Send clipboard sends the Mac's clipboard text to Windows. Text that Windows sends is put on the Mac's clipboard.
- Mute remote stops speaking what the Windows computer says.
- Mute the other computer's microphone silences the Windows computer's microphone on this Mac.
- Send Control+Alt+Delete sends Control+Alt+Delete to Windows.

## Privacy

Files and microphone audio are encrypted end to end with a key made from the connection key, so the oabi.net server can't read them.

Keys you press, NVDA's speech and the clipboard are encrypted on the way to and from oabi.net, like a secure web page, but the server passes them on in a form it could read. NVDA's own Remote Access works the same way. Do not type or send a password through the connection unless you trust the server.

## Keys

The keys are the same as in VO NVDA Remote:

- F12 switches between controlling Windows and using the Mac. You can choose Control+Command+backtick instead. To send F12 itself to Windows, use the "Send F12" button; Caps Lock+F12 still goes to Windows.
- Caps Lock is the NVDA key on Windows while you control it. On the Windows computer, NVDA's "Use Caps Lock as an NVDA modifier key" must be on (NVDA settings, Keyboard).
- Command is Alt, left Option is the Windows key and right Option is the Applications key (change it in Custom Keymap). So Command+F4 on the Mac is Alt+F4 on Windows.

The commands are in the Remote menu in the menu bar (VO+M, then go to Remote), and also as buttons in the window. The menu has: Control the computer / Stop controlling, Microphone on or off, Send file, Send clipboard, Mute or unmute remote, Mute or unmute the other computer's microphone, Send Control+Alt+Delete, Disconnect. While you control Windows your keys go to Windows, so press F12 first to come back to the Mac.

Key capture: "App only" takes the keys only while the Oabi Remote window is in front. "Whole session" takes them everywhere, and needs Accessibility permission in System Settings. Using Caps Lock together with other keys needs Input Monitoring permission.

## Speech

Choose VoiceOver or TTS (the Mac's voice) under Speech Output. TTS reads text that contains Thai with the Mac's Thai voice. The app is in Thai when the Mac's language is Thai.

## Licence

GPL-2 (see LICENSE). NVDA's sounds come from NVDA (GPL-2). The connection sounds come from the Oabi Remote NVDA add-on. Opus 1.5.2 is under the Xiph.Org licence.

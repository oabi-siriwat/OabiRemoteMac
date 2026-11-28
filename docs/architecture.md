# Oabi Remote architecture

The macOS client connects as an NVDA Remote v2 master. `NVDAProtocolTransport` opens TLS to `oabi.net:6837` using Network.framework’s hostname and trust checks. `RemoteSessionController` handles room state, peer presence, privacy, key forwarding, speech, clipboard and reconnect on the main actor. Relay send and receive operations are ordered on a serial queue. A network failure clears local held keys and closes the capture tap. The Oabi NVDA peer releases keys from a controller when the relay reports its departure.

`OabiWire.swift` contains room derivation, file and voice AES-GCM formats, RAS1 packet parsing, the silence gate and jitter state. `RemoteProtocol` serializes NVDA packets and the Oabi privacy and file coordination messages. The legacy option sends the raw channel key for interoperability with NVDA Remote Access.

`OabiVoiceDirection` negotiates one TCP and UDP session per direction. Each direction owns its Network.framework connections, Opus state and audio engine on a serial queue. The microphone tap converts device PCM to mono 48 kHz Int16 and transfers copied samples to the direction’s queue.

`OabiFileJobs` coordinates reservations, offers, consent, cancellation and progress on the main actor. `OabiFileTransfer` exchanges bounded chunks with the HTTPS transfer service and encrypts or authenticates each record. Downloads are held in a temporary file in Downloads until all records authenticate. The final name is published with an exclusive filesystem operation.

`OabiRemote` is the SwiftUI app. `MacRemoteCore.swift` contains the retained AppKit bridges, event tap, HID Caps Lock capture and keyboard mapping. The wire tests are in `Tests/MacRemoteCoreTests/OabiWireTests.swift`.

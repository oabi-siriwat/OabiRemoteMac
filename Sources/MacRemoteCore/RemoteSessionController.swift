import AppKit
@preconcurrency import AVFoundation
import Combine
import CryptoKit
import Foundation
import RemoteProtocol

public enum OabiDialog: Identifiable, Equatable {
    case message(id: UUID, title: String, text: String)
    case receive(OabiFileStatus)
    case stop(OabiFileStatus)

    public var id: String {
        switch self {
        case let .message(id, _, _): id.uuidString
        case let .receive(file): "receive-" + file.id
        case let .stop(file): "stop-" + file.id
        }
    }
}

@MainActor
public final class RemoteSessionController: ObservableObject {
    @Published public private(set) var snapshot = RemoteSessionSnapshot()
    @Published public private(set) var activeConfiguration: RemoteConnectionConfiguration?
    @Published public private(set) var effectivePrivacy: OabiPrivacy = .control
    @Published public private(set) var micOn = false
    @Published public private(set) var muted = false
    /// Silences the other computer's microphone here (user 2026-12-01: "Mute remote" no longer does this)
    @Published public private(set) var otherMicMuted = false
    @Published public private(set) var fileStatus: OabiFileStatus?
    @Published public private(set) var nvdaKey: OabiNVDAKey
    @Published public var dialog: OabiDialog?

    public var hasComputer: Bool { snapshot.peers.contains { $0.connectionType == .slave } }
    public var micAvailable: Bool { hasComputer && effectivePrivacy.allowsMic }
    public var filesAvailable: Bool { hasComputer && effectivePrivacy.allowsFiles }

    private let transport: RemoteTransporting
    private let announcer: AnnouncementPosting
    private let textSpeaker: TextSpeaking
    private let soundPlayer: RemoteSoundPlaying
    private let clipboard: ClipboardManaging
    private let keyCapture: KeyCaptureManaging
    private let permissionChecker: AccessibilityPermissionChecking
    private let globalHotKeyManager: GlobalHotKeyManaging
    private let settingsStore: RemoteSettingsStoring
    private var settings: RemoteAppSettings

    private var eventTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var joinDeadline: Task<Void, Never>?
    private var outboundTask: Task<Void, Never>?
    private var pending: [RemoteEnvelope] = []
    private var activeKeys: [KeyPayload] = []
    private var linkGeneration = 0
    private var departureGeneration = 0
    private var microphoneGeneration = 0
    private var room: String?
    private var keyChecked = false
    private var closing = false
    private var lostWhileControlling = false
    private var announcedTLSFailure = false
    private var announcedConnectFailure = false
    private var privacyByPeer: [Int: OabiPrivacy] = [:]
    private var reportedPrivacy: OabiPrivacy?
    private var playback: OabiVoiceDirection?
    private var capture: OabiVoiceDirection?
    private var voicePlaybackID: UUID?
    private var voiceCaptureID: UUID?
    private var microphonePermissionPending = false
    private var fileJobs: OabiFileJobs?
    private var filePicker: NSOpenPanel?

    public init(
        transport: RemoteTransporting,
        // Defaults are built in the body: main-actor default argument expressions crash
        // Swift 6.1's SILGen when the init is called from another module.
        announcer: AnnouncementPosting? = nil,
        textSpeaker: TextSpeaking? = nil,
        soundPlayer: RemoteSoundPlaying? = nil,
        clipboard: ClipboardManaging? = nil,
        keyCapture: KeyCaptureManaging? = nil,
        permissionChecker: AccessibilityPermissionChecking? = nil,
        globalHotKeyManager: GlobalHotKeyManaging? = nil,
        settingsStore: RemoteSettingsStoring? = nil
    ) {
        let permissionChecker = permissionChecker ?? AccessibilityPermissionManager()
        let settingsStore = settingsStore ?? UserDefaultsRemoteSettingsStore()
        self.transport = transport
        self.announcer = announcer ?? VoiceOverAnnouncementBridge()
        self.textSpeaker = textSpeaker ?? SystemTextSpeaker()
        self.soundPlayer = soundPlayer
            ?? SystemRemoteSoundPlayer(soundDirectories: SystemRemoteSoundPlayer.bundledSoundDirectories)
        self.clipboard = clipboard ?? SystemClipboardManager()
        self.keyCapture = keyCapture ?? EventTapKeyCapture()
        self.permissionChecker = permissionChecker
        self.globalHotKeyManager = globalHotKeyManager ?? CarbonGlobalHotKeyManager()
        self.settingsStore = settingsStore
        let settings = settingsStore.load()
        self.settings = settings
        self.nvdaKey = settings.nvdaKey
        snapshot.accessibilityTrusted = permissionChecker.isTrusted(prompt: false)
        snapshot.keyCaptureScope = settings.keyCaptureScope
        snapshot.globalToggleHotKey = settings.globalToggleHotKey
        snapshot.globalHotKeyDisplay = settings.globalToggleHotKey.displayName
        snapshot.modifierMapping = settings.modifierMapping
        snapshot.speechOutputMode = settings.speechOutputMode

        let (events, continuation) = AsyncStream<TransportEvent>.makeStream()
        transport.onEvent = { event in _ = continuation.yield(event) }
        eventTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.handle(event)
            }
        }
        self.keyCapture.onKeyEvent = { [weak self] event in self?.forwardCaptured(event) }
        self.keyCapture.onCaptureInterrupted = { [weak self] in self?.releaseKeys() }
        self.globalHotKeyManager.onToggleRequested = { [weak self] in self?.toggleControl() }
        updateKeyboardRouting()
        self.globalHotKeyManager.register(hotKey: settings.globalToggleHotKey.hotKey)
    }

    deinit { eventTask?.cancel() }

    public func refreshAccessibilityPermission(prompt: Bool = false) {
        snapshot.accessibilityTrusted = permissionChecker.isTrusted(prompt: prompt)
    }

    public func openAccessibilitySettings() { permissionChecker.openSystemSettings() }

    public func setKeyCaptureScope(_ scope: KeyCaptureScope) {
        if snapshot.keyCaptureScope != scope { stopControl(announce: false) }
        settings.keyCaptureScope = scope
        settingsStore.save(settings)
        snapshot.keyCaptureScope = scope
    }

    public func setGlobalToggleHotKey(_ option: GlobalToggleHotKeyOption) {
        settings.globalToggleHotKey = option
        settingsStore.save(settings)
        snapshot.globalToggleHotKey = option
        snapshot.globalHotKeyDisplay = option.displayName
        updateKeyboardRouting()
        globalHotKeyManager.register(hotKey: option.hotKey)
    }

    public func setModifierMapping(_ mapping: RemoteModifierMapping) {
        releaseKeys()
        settings.modifierMapping = mapping
        settingsStore.save(settings)
        snapshot.modifierMapping = mapping
        updateKeyboardRouting()
    }

    public func setNVDAKey(_ key: OabiNVDAKey) {
        settings.nvdaKey = key
        settingsStore.save(settings)
        nvdaKey = key
        updateKeyboardRouting()
    }

    private func updateKeyboardRouting() {
        keyCapture.updateKeyboardRouting(.init(toggleHotKey: settings.globalToggleHotKey.hotKey,
                                               modifierMapping: settings.modifierMapping, nvdaKey: settings.nvdaKey))
    }

    public func setSpeechOutputMode(_ mode: SpeechOutputMode) {
        textSpeaker.stop()
        settings.speechOutputMode = mode
        settingsStore.save(settings)
        snapshot.speechOutputMode = mode
    }

    public static func keyError(_ key: String) -> String? {
        if key.isEmpty { return "key_empty" }
        if key.utf8.count > 128 { return "key_too_long" }
        if key.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return "key_invalid_chars" }
        return nil
    }

    public func connect(key: String, privacy: OabiPrivacy = .control) async {
        await connect(using: .init(key: key, privacy: privacy))
    }

    public func showKeyError(_ error: String) {
        showMessage(title: error == "key_empty" ? "error_title" : "invalid_key", text: OabiText.get(error))
        announce(error)
    }

    public func connect(using configuration: RemoteConnectionConfiguration) async {
        guard activeConfiguration == nil, !closing else { return }
        if let error = Self.keyError(configuration.key) {
            showKeyError(error)
            return
        }
        activeConfiguration = configuration
        snapshot.phase = .connecting
        keyChecked = false
        lostWhileControlling = false
        announcedTLSFailure = false
        announcedConnectFailure = false
        announce("connecting")
        linkGeneration += 1
        let generation = linkGeneration
        do {
            let channel = try await Task.detached {
                try configuration.privacy.channel(key: configuration.key)
            }.value
            guard activeConfiguration != nil, generation == linkGeneration, !closing else { return }
            room = channel
            await openLink()
        } catch {
            guard generation == linkGeneration, !closing else { return }
            await disconnect(error: "service_failed")
        }
    }

    private func openLink() async {
        guard let configuration = activeConfiguration, !closing else { return }
        linkGeneration += 1
        let generation = linkGeneration
        joinDeadline?.cancel()
        joinDeadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, self.linkGeneration == generation else { return }
            self.linkLost(tlsError: false)
        }
        do {
            try await transport.connect(to: configuration)
        } catch {
            if generation == linkGeneration { linkLost(tlsError: false) }
        }
    }

    public func disconnect() async { await disconnect(error: nil) }

    private func disconnect(error: String?) async {
        guard activeConfiguration != nil, !closing else { return }
        closing = true
        snapshot.phase = .idle
        reconnectTask?.cancel()
        reconnectTask = nil
        joinDeadline?.cancel()
        joinDeadline = nil
        keyCapture.stop()
        snapshot.keyCaptureActive = false
        releaseKeys()
        resetPeerState()
        textSpeaker.stop()
        soundPlayer.stopRemoteSounds()
        play(.disconnected)
        muted = false
        otherMicMuted = false
        if error == nil {
            dialog = nil
            announce("disconnected")
        } else if let error {
            showMessage(title: "error_title", text: OabiText.get(error))
            announce(error)
        }
        let transport = self.transport
        let drainLimit = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            if !Task.isCancelled { await transport.disconnect() }
        }
        await outboundTask?.value
        drainLimit.cancel()
        linkGeneration += 1
        pending.removeAll()
        await transport.disconnect()
        room = nil
        activeConfiguration = nil
        closing = false
    }

    private func linkLost(tlsError: Bool) {
        guard activeConfiguration != nil, !closing, snapshot.phase != .reconnecting || joinDeadline != nil else { return }
        let joined = isJoined
        let controlling = snapshot.phase == .controlling
        let micWasOn = micOn
        if controlling { lostWhileControlling = true }
        stopControl(announce: false)
        linkGeneration += 1
        let generation = linkGeneration
        pending.removeAll()
        outboundTask?.cancel()
        outboundTask = nil
        joinDeadline?.cancel()
        joinDeadline = nil
        snapshot.phase = .reconnecting
        resetPeerState()
        textSpeaker.stop()
        soundPlayer.stopRemoteSounds()
        if joined { play(.disconnected) }
        if tlsError && !announcedTLSFailure {
            announcedTLSFailure = true
            announce("tls_failed")
        } else if controlling {
            announceText(Self.withMicOff("computer_left", micWasOn))
        } else if joined {
            announceText(Self.withMicOff("reconnecting", micWasOn))
        } else if !keyChecked, !announcedTLSFailure, !announcedConnectFailure {
            // never joined yet: say once that it does not work, the retries after that are silent
            announcedConnectFailure = true
            announce("mac_connect_failed")
        }
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self, transport] in
            await transport.disconnect()
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self, self.linkGeneration == generation else { return }
            await self.openLink()
        }
    }

    private func resetPeerState() {
        departureGeneration += 1
        snapshot.peers = []
        snapshot.latestAnnouncement = nil
        privacyByPeer.removeAll()
        reportedPrivacy = nil
        effectivePrivacy = .control
        filePicker?.cancel(nil)
        filePicker = nil
        fileJobs?.close()
        fileJobs = nil
        stopVoice()
    }

    private func handle(_ event: TransportEvent) {
        guard activeConfiguration != nil, !closing else { return }
        switch event {
        case .connected:
            guard let room, joinDeadline != nil, !isJoined else { return }
            enqueue(.protocolVersion(.init(version: remoteProtocolVersion)))
            enqueue(.join(.init(channel: room, connectionType: .master)))
        case .disconnected:
            linkLost(tlsError: false)
        case .tlsFailure:
            linkLost(tlsError: true)
        case .decodeFailure:
            appendEvent(OabiText.get("mac_decode_error"))
        case let .message(envelope):
            handleMessage(envelope)
        }
    }

    private func handleMessage(_ envelope: RemoteEnvelope) {
        switch envelope.message {
        case let .channelJoined(payload):
            joined(payload)
            return
        case .versionMismatch:
            Task { await disconnect(error: "server_incompatible") }
            return
        case let .motd(payload):
            showMotd(payload)
            return
        default: break
        }

        guard isJoined else { return }
        switch envelope.message {
        case let .clientJoined(payload):
            peerJoined(payload.client)
        case let .clientLeft(payload):
            peerLeft(payload.clientID)
        case let .oabi(type, fields):
            guard let origin = envelope.origin, let peer = snapshot.peers.first(where: { $0.id == origin }) else { return }
            if type == .privacy, let privacy = fields.string("privacy").flatMap(OabiPrivacy.init(rawValue:)) {
                let newPeer = privacyByPeer[origin] == nil
                privacyByPeer[origin] = privacy
                if newPeer {
                    // the computer that joined later may not have sent its type yet: answer it
                    sendPrivacy()
                    reportPeer(privacy)
                }
                applyPrivacy()
            } else if peer.connectionType == .slave {
                fileJobs?.receive(type, peer: origin, fields: fields)
            }
        case .setBrailleInfo:
            if !snapshot.peers.isEmpty { sendBraille() }
        case let .speak(payload) where !muted:
            let strings = payload.sequence.compactMap { item -> String? in
                if case let .text(value) = item { return value }
                return nil
            }
            let text = strings.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                if payload.priority == "2" || payload.priority == "high" { textSpeaker.stop() }
                snapshot.latestAnnouncement = text
                deliverSpeech(text)
            }
        case .cancel where !muted:
            snapshot.latestAnnouncement = nil
            textSpeaker.stop()
        case let .pauseSpeech(paused) where !muted:
            textSpeaker.pause(paused)
        case let .tone(hz, length, left, right) where !muted:
            soundPlayer.playTone(hz: hz, lengthMilliseconds: length, left: left, right: right)
        case let .wave(path, _) where !muted:
            let name = Self.waveName(fromRemotePath: path)
            let lower = name.lowercased()
            switch lower {
            // cue names of add-on 1.1 and older; 1.2 plays NVDA Remote's own names, which exist here as they are
            case "peerjoined": soundPlayer.playWave(named: "controlling")
            case "peerleft": soundPlayer.playWave(named: "disconnected")
            case "clipboardsent": soundPlayer.playWave(named: "clipboardPush")
            case "clipboardreceived": soundPlayer.playWave(named: "clipboardReceive")
            default:
                soundPlayer.playWave(named: name)
            }
        case let .setClipboardText(payload):
            clipboard.setString(payload.text)
            play(.clipboardReceive)
        case .nvdaNotConnected:
            textSpeaker.stop()
            announce("nvda_unavailable")
        default: break
        }
    }

    private func joined(_ payload: ChannelJoinedPayload) {
        guard let configuration = activeConfiguration, let room, payload.channel.utf8.elementsEqual(room.utf8),
              joinDeadline != nil, !isJoined else { return }
        if !keyChecked {
            keyChecked = true
            if payload.clients.contains(where: { $0.connectionType == .master }) {
                joinDeadline?.cancel()
                joinDeadline = nil
                Task { await disconnect(error: "key_in_use") }
                return
            }
        }
        joinDeadline?.cancel()
        joinDeadline = nil
        snapshot.phase = .connected
        var seen: Set<Int> = []
        snapshot.peers = payload.clients.filter { $0.id >= 0 && seen.insert($0.id).inserted }
        fileJobs = OabiFileJobs(secret: configuration.key, send: { [weak self] in self?.enqueue($0) },
                               allowed: { [weak self] in self?.filesAvailable == true },
                               changed: { [weak self] in self?.updateFileStatus($0) },
                               notice: { [weak self] in self?.announceText($0) })
        if !snapshot.peers.isEmpty {
            sendBraille()
            sendPrivacy()
        }
        // As in NVDA Remote (and the PC add-on 1.4): when the computer is already waiting, the "controlling"
        // sound (the two have met) is what is heard, not "connected"
        play(snapshot.peers.isEmpty ? .connected : .peerJoined)
        announce("connected_with", configuration.privacy.reportLabel)
        snapshot.peers.forEach { watchPeer($0) }
        computerReturned()
    }

    // Connection report (as the PC add-on 1.4): "Target connected with Normal connection, match". A plain NVDA
    // Remote never sends oabi_privacy, so in an old-Remote room a computer silent for 3 s is reported as old Remote.
    private func reportPeer(_ privacy: OabiPrivacy) {
        guard let configuration = activeConfiguration else { return }
        let result = OabiText.get(privacy == configuration.privacy ? "match" : "not_match")
        announceText(OabiText.get("target_connected_with", privacy.reportLabel) + ", " + result)
    }

    private func watchPeer(_ client: RemoteClientDescriptor) {
        guard activeConfiguration?.privacy == .legacy, client.connectionType == .slave else { return }
        let id = client.id
        let currentRoom = room
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, self.isJoined, self.room == currentRoom,
                  self.snapshot.peers.contains(where: { $0.id == id }), self.privacyByPeer[id] == nil else { return }
            self.reportPeer(.legacy)
        }
    }

    private func peerJoined(_ client: RemoteClientDescriptor) {
        guard client.id >= 0, !snapshot.peers.contains(where: { $0.id == client.id }) else { return }
        snapshot.peers.append(client)
        if client.connectionType == .slave { departureGeneration += 1 }
        play(.peerJoined)
        sendBraille()
        sendPrivacy()
        applyPrivacy()
        watchPeer(client)
        computerReturned()
    }

    private func peerLeft(_ id: Int) {
        guard let peer = snapshot.peers.first(where: { $0.id == id }) else { return }
        snapshot.peers.removeAll { $0.id == id }
        privacyByPeer.removeValue(forKey: id)
        fileJobs?.peerLeft(id)
        play(.peerLeft)
        let micStopped = applyPrivacy(announceMic: false)
        if peer.connectionType == .slave, !hasComputer {
            departureGeneration += 1
            let token = departureGeneration
            if snapshot.phase == .controlling {
                stopControl(announce: false)
                lostWhileControlling = true
                textSpeaker.stop()
                announceText(Self.withMicOff("computer_left", micStopped))
            } else {
                if micStopped { announce("mic_off") }
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    guard let self, self.departureGeneration == token, self.isJoined, !self.hasComputer else { return }
                    self.announce("computer_left")
                }
            }
        } else if micStopped {
            announce("mic_off")
        }
    }

    /// One announcement: a second one would cut the first off in VoiceOver.
    private static func withMicOff(_ key: String, _ micStopped: Bool) -> String {
        OabiText.get(key) + (micStopped ? " " + OabiText.get("mic_off") : "")
    }

    private func computerReturned() {
        guard hasComputer, lostWhileControlling else { return }
        lostWhileControlling = false
        announce("computer_back")
    }

    private func sendBraille() { enqueue(.setBrailleInfo(name: "noBraille", numCells: 0)) }

    private func sendPrivacy() {
        if !snapshot.peers.isEmpty, let configuration = activeConfiguration {
            enqueue(.oabi(.privacy, ["privacy": .string(configuration.privacy.rawValue)]))
        }
    }

    /// Returns whether this turned the microphone off.
    @discardableResult
    private func applyPrivacy(announceMic: Bool = true) -> Bool {
        guard let configuration = activeConfiguration, let room else { return false }
        let micWasOn = micOn
        let before = effectivePrivacy
        let negotiated = !snapshot.peers.isEmpty && snapshot.peers.allSatisfy { privacyByPeer[$0.id] != nil }
        effectivePrivacy = negotiated ? configuration.privacy.combine(Array(privacyByPeer.values)) : .control
        let micStopped = micWasOn && !micAvailable
        if !micAvailable {
            stopVoice()
            if micStopped, announceMic { announce("mic_off") }
        } else if playback == nil {
            let id = UUID()
            voicePlaybackID = id
            let direction = OabiVoiceDirection(key: configuration.key, room: room, capture: false, muted: otherMicMuted) { [weak self] in
                Task { @MainActor in
                    if let self, self.voicePlaybackID == id { self.announce("playback_unavailable") }
                }
            }
            playback = direction
            direction.start()
        }
        if before.allowsFiles, !filesAvailable { fileJobs?.privacyLost() }
        if negotiated, reportedPrivacy != effectivePrivacy {
            reportedPrivacy = effectivePrivacy
            // after "..., match" this only repeats it; said when the types differ, to tell what really works
            if privacyByPeer.values.contains(where: { $0 != configuration.privacy }) {
                announce("connection_privacy", effectivePrivacy.label)
            }
        }
        return micStopped
    }

    public func toggleMicrophone() async {
        if micOn || microphonePermissionPending {
            stopCapture()
            announce("mic_off")
            return
        }
        guard micAvailable, let configuration = activeConfiguration, let room else { announce("mic_unavailable"); return }
        microphoneGeneration += 1
        let generation = microphoneGeneration
        microphonePermissionPending = true
        let permission = await AVCaptureDevice.requestAccess(for: .audio)
        guard microphoneGeneration == generation else { return }
        microphonePermissionPending = false
        guard permission else { announce("mic_permission"); return }
        guard micAvailable, !closing else { return }
        let id = UUID()
        voiceCaptureID = id
        let direction = OabiVoiceDirection(key: configuration.key, room: room, capture: true) { [weak self] in
            Task { @MainActor in
                guard let self, self.voiceCaptureID == id else { return }
                self.stopCapture()
                self.announce("mic_unavailable")
            }
        }
        capture = direction
        micOn = true
        direction.start()
        announce("mic_on")
    }

    private func stopCapture() {
        microphoneGeneration += 1
        microphonePermissionPending = false
        voiceCaptureID = nil
        capture?.stop()
        capture = nil
        micOn = false
    }

    private func stopVoice() {
        stopCapture()
        voicePlaybackID = nil
        playback?.stop()
        playback = nil
    }

    public func toggleMute() {
        guard isJoined else { return }
        muted.toggle()
        if muted {
            textSpeaker.stop()
            soundPlayer.stopRemoteSounds()
        }
        announce(muted ? "remote_muted" : "remote_unmuted")
    }

    public func toggleOtherMicrophone() {
        guard isJoined else { return }
        guard micAvailable else { announce("mic_unavailable"); return }
        otherMicMuted.toggle()
        playback?.setMuted(otherMicMuted)
        announce(otherMicMuted ? "other_mic_muted" : "other_mic_unmuted")
    }

    public func chooseFile() {
        guard let fileJobs else { announce("files_unavailable"); return }
        guard fileJobs.available(), filePicker == nil else { return }
        stopControl(announce: false)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = OabiText.get("send_file")
        filePicker = panel
        panel.begin { [weak self, weak panel] response in
            MainActor.assumeIsolated {
                guard let self, let panel, self.filePicker === panel else { return }
                self.filePicker = nil
                if response == .OK, let source = panel.url { self.fileJobs?.choose(source) }
            }
        }
    }

    private func updateFileStatus(_ status: OabiFileStatus?) {
        let previous = fileStatus
        fileStatus = status
        if status == nil {
            if let previous {
                let matchesPrompt = dialog?.id == "receive-" + previous.id
                let matchesStop = dialog?.id == "stop-" + previous.id
                if matchesPrompt || matchesStop { dialog = nil }
            }
        } else if let status, status.phase == .prompt, previous?.id != status.id {
            filePicker?.cancel(nil)
            let controlling = snapshot.phase == .controlling
            stopControl(announce: false)
            dialog = .receive(status)
            bringToFront()
            // the keys are back on this Mac, maybe in another app: say both in one announcement
            announceText((controlling ? OabiText.get("mac_controlling_local") + ". " : "")
                         + OabiText.get("mac_file_incoming", status.name))
        }
    }

    public func requestStopFile() {
        guard let status = fileStatus, status.phase != .prompt else { return }
        stopControl(announce: false)
        dialog = .stop(status)
    }

    public func answerFile(id: String, accepted: Bool) { fileJobs?.answer(id: id, accepted: accepted) }
    public func stopFile(id: String) { fileJobs?.cancel(id: id) }

    public func toggleControl() {
        guard !closing else { return }
        if snapshot.phase == .controlling {
            stopControl(announce: true)
            return
        }
        guard isJoined, hasComputer else { announce("no_computer"); return }
        if snapshot.keyCaptureScope == .session {
            snapshot.accessibilityTrusted = permissionChecker.isTrusted(prompt: true)
            guard snapshot.accessibilityTrusted else { announce("mac_accessibility_needed"); return }
        } else {
            bringToFront()?.makeFirstResponder(nil)
        }
        snapshot.keyCaptureActive = keyCapture.start(scope: snapshot.keyCaptureScope)
        guard snapshot.keyCaptureActive else { announce("mac_capture_failed"); return }
        snapshot.phase = .controlling
        announce("controlling")
        if nvdaKey == .capsLock && !keyCapture.isPhysicalCapsLockAvailable { announce("mac_input_monitoring_needed") }
    }

    @discardableResult
    private func bringToFront() -> NSWindow? {
        guard let app = NSApp else { return nil }
        app.activate(ignoringOtherApps: true)
        let window = app.keyWindow ?? app.windows.first
        window?.makeKeyAndOrderFront(nil)
        return window
    }

    private func stopControl(announce shouldAnnounce: Bool) {
        guard snapshot.phase == .controlling else { return }
        keyCapture.stop()
        snapshot.keyCaptureActive = false
        snapshot.phase = .connected
        releaseKeys()
        if shouldAnnounce { announce("mac_controlling_local") }
    }

    /// Runs one of the Remote menu's commands.
    public func run(_ command: OabiLocalCommand) {
        switch command {
        case .control: toggleControl()
        case .mic: Task { await toggleMicrophone() }
        case .file: chooseFile()
        case .clipboard: Task { await pushClipboard() }
        case .mute: toggleMute()
        case .otherMic: toggleOtherMicrophone()
        case .sas: Task { await sendCtrlAltDelete() }
        case .disconnect: Task { await disconnect() }
        }
    }

    private func forwardCaptured(_ event: CapturedKeyEvent) {
        guard snapshot.phase == .controlling, !closing else { return }
        if event.isToggleHotKey, event.pressed,
           !activeKeys.contains(where: { $0.vkCode == nvdaKey.windowsCode || $0.vkCode == 0x14 }) {
            globalHotKeyManager.ignoreUntilReleased()
            // Avoid tearing down an event tap inside its C callback.
            Task { self.stopControl(announce: true) }
            return
        }
        let hasDown = activeKeys.contains { $0.vkCode == event.vkCode && $0.extended == event.extended }
        guard event.pressed || hasDown else { return }
        forward(.init(vkCode: event.vkCode, scanCode: event.scanCode, extended: event.extended, pressed: event.pressed))
    }

    private func forward(_ key: KeyPayload) {
        let index = activeKeys.firstIndex { $0.vkCode == key.vkCode && $0.extended == key.extended }
        if key.pressed, index == nil { activeKeys.append(key) }
        if !key.pressed, let index { activeKeys.remove(at: index) }
        enqueue(.key(key))
    }

    private func releaseKeys() {
        let keys = activeKeys
        activeKeys.removeAll(keepingCapacity: true)
        for key in keys.reversed() {
            enqueue(.key(.init(vkCode: key.vkCode, scanCode: key.scanCode, extended: key.extended, pressed: false)))
        }
    }

    public func sendRemoteKey(vkCode: UInt16, scanCode: UInt16? = nil, extended: Bool = false, pressed: Bool = true) async {
        guard hasComputer, !closing else { return }
        forward(.init(vkCode: vkCode, scanCode: scanCode, extended: extended, pressed: pressed))
    }

    public func pushClipboard() async {
        guard let text = clipboard.currentString(), !text.isEmpty else { announce("clipboard_empty"); return }
        guard hasComputer, !closing else { announce("no_computer"); return }
        enqueue(.setClipboardText(.init(text: text)))
        play(.clipboardPush)
    }

    public func copyLatestTextToClipboard() {
        guard let text = snapshot.latestAnnouncement, !text.isEmpty else { return }
        clipboard.setString(text)
    }

    public func sendCtrlAltDelete() async {
        guard hasComputer, !closing else { announce("no_computer"); return }
        enqueue(.sendSAS)
    }

    public func speakDiagnostic(_ text: String) { announceText(text) }

    private var isJoined: Bool { snapshot.phase == .connected || snapshot.phase == .controlling }

    private func enqueue(_ message: RemoteMessage) {
        pending.append(.init(message: message))
        guard outboundTask == nil else { return }
        let generation = linkGeneration
        outboundTask = Task { [weak self] in
            guard let self else { return }
            await self.drainOutbound(generation)
        }
    }

    private func drainOutbound(_ generation: Int) async {
        while generation == linkGeneration, !pending.isEmpty {
            let envelope = pending.removeFirst()
            do {
                try await transport.send(envelope)
            } catch {
                guard generation == linkGeneration else { return }
                if !closing {
                    linkLost(tlsError: false)
                    return
                }
            }
        }
        if generation == linkGeneration { outboundTask = nil }
    }

    private func showMotd(_ payload: MotdPayload) {
        let text = payload.motd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let digest = Data(SHA256.hash(data: Data(text.utf8))).hex
        let defaults = UserDefaults.standard
        guard payload.forceDisplay || defaults.string(forKey: "oabi.lastMotd") != digest else { return }
        guard dialog == nil else { return }
        defaults.set(digest, forKey: "oabi.lastMotd")
        showMessage(title: "motd_title", text: text)
    }

    private func showMessage(title: String, text: String) {
        stopControl(announce: false)
        dialog = .message(id: UUID(), title: OabiText.get(title), text: text)
    }

    private func play(_ cue: RemoteSoundCue) { soundPlayer.playCue(named: cue.waveName) }

    private func announce(_ key: String, _ argument: String? = nil) {
        announceText(argument.map { OabiText.get(key, $0) } ?? OabiText.get(key))
    }

    private func announceText(_ text: String) {
        deliverSpeech(text)
        appendEvent(text)
    }

    private func deliverSpeech(_ text: String) {
        switch snapshot.speechOutputMode {
        case .voiceOver: announcer.post(text)
        case .tts: textSpeaker.speak(text)
        }
    }

    private func appendEvent(_ text: String) {
        snapshot.eventLog.insert(.init(message: text), at: 0)
        if snapshot.eventLog.count > 50 { snapshot.eventLog.removeLast() }
    }

    nonisolated static func waveName(fromRemotePath path: String) -> String {
        let name = path.split(whereSeparator: { $0 == "\\" || $0 == "/" }).last.map(String.init) ?? path
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return name }
        return String(name[..<dot])
    }
}

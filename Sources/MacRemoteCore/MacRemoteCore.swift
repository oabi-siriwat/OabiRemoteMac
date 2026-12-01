import AppKit
import AVFoundation
@preconcurrency import ApplicationServices
@preconcurrency import Carbon
import CoreGraphics
import Foundation
@preconcurrency import IOKit.hid
import RemoteProtocol

public struct RemoteConnectionConfiguration: Equatable, Sendable {
    public let key: String
    public let privacy: OabiPrivacy
    public var host: String { "oabi.net" }
    public var port: UInt16 { 6837 }

    public init(key: String, privacy: OabiPrivacy = .control) {
        self.key = key
        self.privacy = privacy
    }
}

public enum RemoteSessionPhase: Equatable, Sendable {
    case idle
    case connecting
    case reconnecting
    case connected
    case controlling
}

public enum KeyCaptureScope: String, CaseIterable, Codable, Equatable, Sendable {
    case application = "app_only"
    case session = "whole_session"
}

public struct ToggleHotKey: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var displayName: String

    public init(keyCode: UInt32, modifiers: UInt32, displayName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.displayName = displayName
    }

    public static let fixedControlCommandBacktick = ToggleHotKey(
        keyCode: UInt32(kVK_ANSI_Grave),
        modifiers: UInt32(controlKey | cmdKey),
        displayName: "Control+Command+`"
    )

    public static let fixedControlShiftCommandR = ToggleHotKey(
        keyCode: UInt32(kVK_F12),
        modifiers: 0,
        displayName: "F12"
    )

    func matches(keyCode: UInt16, modifiers: CGEventFlags) -> Bool {
        keyCode == self.keyCode && modifiers.intersection(Self.cgComparableFlags) == requiredCGEventFlags
    }

    func matches(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        keyCode == self.keyCode && modifiers.intersection(Self.nsComparableFlags) == requiredNSEventFlags
    }

    private var requiredCGEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers & UInt32(controlKey) != 0 {
            flags.insert(.maskControl)
        }
        if modifiers & UInt32(cmdKey) != 0 {
            flags.insert(.maskCommand)
        }
        if modifiers & UInt32(optionKey) != 0 {
            flags.insert(.maskAlternate)
        }
        if modifiers & UInt32(shiftKey) != 0 {
            flags.insert(.maskShift)
        }
        return flags
    }

    private var requiredNSEventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 {
            flags.insert(.control)
        }
        if modifiers & UInt32(cmdKey) != 0 {
            flags.insert(.command)
        }
        if modifiers & UInt32(optionKey) != 0 {
            flags.insert(.option)
        }
        if modifiers & UInt32(shiftKey) != 0 {
            flags.insert(.shift)
        }
        return flags
    }

    private static let cgComparableFlags: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
    private static let nsComparableFlags: NSEvent.ModifierFlags = [.control, .command, .option, .shift]
}

public enum GlobalToggleHotKeyOption: String, CaseIterable, Codable, Equatable, Sendable {
    case controlCommandBacktick
    case controlShiftCommandR

    public var hotKey: ToggleHotKey {
        switch self {
        case .controlCommandBacktick:
            return .fixedControlCommandBacktick
        case .controlShiftCommandR:
            return .fixedControlShiftCommandR
        }
    }

    public var displayName: String {
        hotKey.displayName
    }
}

public enum RemoteModifierTarget: String, CaseIterable, Codable, Equatable, Sendable {
    case leftControl
    case rightControl
    case leftAlt
    case rightAlt
    case leftShift
    case rightShift
    case leftWindows
    case rightWindows
    case application

    public var displayName: String {
        switch self {
        case .leftControl:
            OabiText.mac("Left Ctrl", "Ctrl ซ้าย")
        case .rightControl:
            OabiText.mac("Right Ctrl", "Ctrl ขวา")
        case .leftAlt:
            OabiText.mac("Left Alt", "Alt ซ้าย")
        case .rightAlt:
            OabiText.mac("Right Alt", "Alt ขวา")
        case .leftShift:
            OabiText.mac("Left Shift", "Shift ซ้าย")
        case .rightShift:
            OabiText.mac("Right Shift", "Shift ขวา")
        case .leftWindows:
            OabiText.mac("Left Windows", "Windows ซ้าย")
        case .rightWindows:
            OabiText.mac("Right Windows", "Windows ขวา")
        case .application:
            OabiText.mac("Application", "เมนูแอปพลิเคชัน")
        }
    }

    var vkCode: UInt16 {
        switch self {
        case .leftControl:
            0xA2
        case .rightControl:
            0xA3
        case .leftAlt:
            0xA4
        case .rightAlt:
            0xA5
        case .leftShift:
            0xA0
        case .rightShift:
            0xA1
        case .leftWindows:
            0x5B
        case .rightWindows:
            0x5C
        case .application:
            0x5D
        }
    }

    var extended: Bool {
        MacVirtualKeyMapper.isExtended(vkCode: vkCode)
    }

    var scanCode: UInt16? {
        MacVirtualKeyMapper.windowsScanCode(for: vkCode)
    }
}

public struct RemoteModifierMapping: Equatable, Sendable {
    public var leftControl: RemoteModifierTarget
    public var rightControl: RemoteModifierTarget
    public var leftOption: RemoteModifierTarget
    public var rightOption: RemoteModifierTarget
    public var leftCommand: RemoteModifierTarget
    public var rightCommand: RemoteModifierTarget
    public var leftShift: RemoteModifierTarget
    public var rightShift: RemoteModifierTarget

    public init(
        leftControl: RemoteModifierTarget = .leftControl,
        rightControl: RemoteModifierTarget = .rightControl,
        leftOption: RemoteModifierTarget = .leftWindows,
        rightOption: RemoteModifierTarget = .application,
        leftCommand: RemoteModifierTarget = .leftAlt,
        rightCommand: RemoteModifierTarget = .rightAlt,
        leftShift: RemoteModifierTarget = .leftShift,
        rightShift: RemoteModifierTarget = .rightShift
    ) {
        self.leftControl = leftControl
        self.rightControl = rightControl
        self.leftOption = leftOption
        self.rightOption = rightOption
        self.leftCommand = leftCommand
        self.rightCommand = rightCommand
        self.leftShift = leftShift
        self.rightShift = rightShift
    }

    public static let `default` = RemoteModifierMapping()

    fileprivate func target(for keyCode: CGKeyCode) -> RemoteModifierTarget? {
        switch keyCode {
        case 59:
            return leftControl
        case 62:
            return rightControl
        case 58:
            return leftOption
        case 61:
            return rightOption
        case 55:
            return leftCommand
        case 54:
            return rightCommand
        case 56:
            return leftShift
        case 60:
            return rightShift
        default:
            return nil
        }
    }
}

extension RemoteModifierMapping: Codable {
    private enum CodingKeys: String, CodingKey {
        case leftControl
        case rightControl
        case leftOption
        case rightOption
        case leftCommand
        case rightCommand
        case leftShift
        case rightShift
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            leftControl: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .leftControl) ?? .leftControl,
            rightControl: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .rightControl) ?? .rightControl,
            leftOption: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .leftOption) ?? .leftWindows,
            rightOption: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .rightOption) ?? .application,
            leftCommand: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .leftCommand) ?? .leftAlt,
            rightCommand: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .rightCommand) ?? .rightAlt,
            leftShift: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .leftShift) ?? .leftShift,
            rightShift: try container.decodeIfPresent(RemoteModifierTarget.self, forKey: .rightShift) ?? .rightShift
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(leftControl, forKey: .leftControl)
        try container.encode(rightControl, forKey: .rightControl)
        try container.encode(leftOption, forKey: .leftOption)
        try container.encode(rightOption, forKey: .rightOption)
        try container.encode(leftCommand, forKey: .leftCommand)
        try container.encode(rightCommand, forKey: .rightCommand)
        try container.encode(leftShift, forKey: .leftShift)
        try container.encode(rightShift, forKey: .rightShift)
    }
}

public enum OabiNVDAKey: String, CaseIterable, Codable, Sendable {
    case insert, capsLock

    public var label: String { OabiText.get(self == .insert ? "insert_key" : "caps_key") }
    var macCode: CGKeyCode { self == .insert ? 114 : 57 }
    var windowsCode: UInt16 { self == .insert ? 0x2D : 0x14 }
}

public enum OabiLocalCommand: Sendable {
    case control, mic, file, clipboard, mute, otherMic, sas, disconnect
}

public struct KeyboardRoutingConfiguration: Equatable, Sendable {
    public var toggleHotKey: ToggleHotKey
    public var modifierMapping: RemoteModifierMapping
    public var nvdaKey: OabiNVDAKey

    public init(
        toggleHotKey: ToggleHotKey = GlobalToggleHotKeyOption.controlShiftCommandR.hotKey,
        modifierMapping: RemoteModifierMapping = .default,
        nvdaKey: OabiNVDAKey = .capsLock
    ) {
        self.toggleHotKey = toggleHotKey
        self.modifierMapping = modifierMapping
        self.nvdaKey = nvdaKey
    }
}

public enum SpeechOutputMode: String, CaseIterable, Codable, Equatable, Sendable {
    case voiceOver
    case tts

    public var displayName: String {
        switch self {
        case .voiceOver:
            "VoiceOver"
        case .tts:
            OabiText.mac("TTS", "ระบบสังเคราะห์เสียงพูด (TTS)")
        }
    }
}

public struct RemoteAppSettings: Equatable, Sendable {
    public var keyCaptureScope: KeyCaptureScope
    public var globalToggleHotKey: GlobalToggleHotKeyOption
    public var modifierMapping: RemoteModifierMapping
    public var speechOutputMode: SpeechOutputMode
    public var nvdaKey: OabiNVDAKey

    public init(
        keyCaptureScope: KeyCaptureScope = .session,
        globalToggleHotKey: GlobalToggleHotKeyOption = .controlShiftCommandR,
        modifierMapping: RemoteModifierMapping = .default,
        speechOutputMode: SpeechOutputMode = .voiceOver,
        nvdaKey: OabiNVDAKey = .capsLock
    ) {
        self.keyCaptureScope = keyCaptureScope
        self.globalToggleHotKey = globalToggleHotKey
        self.modifierMapping = modifierMapping
        self.speechOutputMode = speechOutputMode
        self.nvdaKey = nvdaKey
    }
}

extension RemoteAppSettings: Codable {
    private enum CodingKeys: String, CodingKey {
        case keyCaptureScope
        case globalToggleHotKey
        case modifierMapping
        case speechOutputMode
        case nvdaKey
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            keyCaptureScope: try container.decodeIfPresent(KeyCaptureScope.self, forKey: .keyCaptureScope) ?? .session,
            globalToggleHotKey: try container.decodeIfPresent(GlobalToggleHotKeyOption.self, forKey: .globalToggleHotKey) ?? .controlShiftCommandR,
            modifierMapping: try container.decodeIfPresent(RemoteModifierMapping.self, forKey: .modifierMapping) ?? .default,
            speechOutputMode: try container.decodeIfPresent(SpeechOutputMode.self, forKey: .speechOutputMode) ?? .voiceOver,
            nvdaKey: .capsLock  // always Caps Lock, like VO NVDA Remote
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keyCaptureScope, forKey: .keyCaptureScope)
        try container.encode(globalToggleHotKey, forKey: .globalToggleHotKey)
        try container.encode(modifierMapping, forKey: .modifierMapping)
        try container.encode(speechOutputMode, forKey: .speechOutputMode)
        try container.encode(nvdaKey, forKey: .nvdaKey)
    }
}

public struct RemoteEventRecord: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = .now, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
    }
}

public struct RemoteSessionSnapshot: Equatable, Sendable {
    public var phase: RemoteSessionPhase
    public var peers: [RemoteClientDescriptor]
    public var latestAnnouncement: String?
    public var accessibilityTrusted: Bool
    public var keyCaptureActive: Bool
    public var keyCaptureScope: KeyCaptureScope
    public var globalToggleHotKey: GlobalToggleHotKeyOption
    public var globalHotKeyDisplay: String
    public var modifierMapping: RemoteModifierMapping
    public var speechOutputMode: SpeechOutputMode
    public var eventLog: [RemoteEventRecord]

    public init(
        phase: RemoteSessionPhase = .idle,
        peers: [RemoteClientDescriptor] = [],
        latestAnnouncement: String? = nil,
        accessibilityTrusted: Bool = false,
        keyCaptureActive: Bool = false,
        keyCaptureScope: KeyCaptureScope = .session,
        globalToggleHotKey: GlobalToggleHotKeyOption = .controlShiftCommandR,
        globalHotKeyDisplay: String = "F12",
        modifierMapping: RemoteModifierMapping = .default,
        speechOutputMode: SpeechOutputMode = .voiceOver,
        eventLog: [RemoteEventRecord] = []
    ) {
        self.phase = phase
        self.peers = peers
        self.latestAnnouncement = latestAnnouncement
        self.accessibilityTrusted = accessibilityTrusted
        self.keyCaptureActive = keyCaptureActive
        self.keyCaptureScope = keyCaptureScope
        self.globalToggleHotKey = globalToggleHotKey
        self.globalHotKeyDisplay = globalHotKeyDisplay
        self.modifierMapping = modifierMapping
        self.speechOutputMode = speechOutputMode
        self.eventLog = eventLog
    }
}

public enum TransportEvent: Sendable {
    case connected
    case disconnected(String?)
    case tlsFailure
    case message(RemoteEnvelope)
    case decodeFailure(String)
}

public protocol RemoteTransporting: AnyObject, Sendable {
    var onEvent: (@Sendable (TransportEvent) -> Void)? { get set }
    func connect(to configuration: RemoteConnectionConfiguration) async throws
    func send(_ envelope: RemoteEnvelope) async throws
    func disconnect() async
}

public protocol AnnouncementPosting: Sendable {
    func post(_ text: String)
}

@MainActor
public protocol TextSpeaking: AnyObject {
    func speak(_ text: String)
    func stop()
    func pause(_ paused: Bool)
}

public extension TextSpeaking {
    func pause(_ paused: Bool) {}
}

/// Oabi session cues and existing NVDA error cue, named after the wave files in NVDA's `waves` folder.
public enum RemoteSoundCue: String, CaseIterable, Sendable {
    case connected
    case disconnected
    case peerJoined
    case peerLeft
    case clipboardPush
    case clipboardReceive
    case error

    /// The wave played for this cue: the user's own set, named as in NVDA Remote (2026-12-01):
    /// the computers meet = controlling, a computer leaves = disconnected.
    public var waveName: String {
        switch self {
        case .connected: "connected"
        case .disconnected, .peerLeft: "disconnected"
        case .peerJoined: "controlling"
        case .clipboardPush: "clipboardPush"
        case .clipboardReceive: "clipboardReceive"
        case .error: "error"
        }
    }
}

@MainActor
public protocol RemoteSoundPlaying: AnyObject {
    /// Plays an NVDA wave by base name (e.g. "browseMode"). Returns false when
    /// no matching sound is available locally.
    @discardableResult
    func playWave(named name: String) -> Bool
    func playCue(named name: String)
    /// Plays a beep like NVDA's `tones.beep`; `left`/`right` are 0-100 volumes.
    func playTone(hz: Double, lengthMilliseconds: Double, left: Double, right: Double)
    func stopRemoteSounds()
}

public extension RemoteSoundPlaying {
    func playCue(named name: String) { playWave(named: name) }
    func stopRemoteSounds() {}
}

@MainActor
public protocol ClipboardManaging: Sendable {
    func currentString() -> String?
    func setString(_ string: String)
}

public struct CapturedKeyEvent: Equatable, Sendable {
    public let vkCode: UInt16
    public let scanCode: UInt16?
    public let extended: Bool
    public let pressed: Bool
    public let isToggleHotKey: Bool
    public let eventTime: TimeInterval

    public init(
        vkCode: UInt16,
        scanCode: UInt16? = nil,
        extended: Bool = false,
        pressed: Bool,
        isToggleHotKey: Bool = false,
        eventTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        self.vkCode = vkCode
        self.scanCode = scanCode
        self.extended = extended
        self.pressed = pressed
        self.isToggleHotKey = isToggleHotKey
        self.eventTime = eventTime
    }
}

@MainActor
public protocol KeyCaptureManaging: AnyObject {
    var onKeyEvent: ((CapturedKeyEvent) -> Void)? { get set }
    /// Called when key state may be out of sync (events lost, focus lost), so
    /// every key held on the remote machine should be released.
    var onCaptureInterrupted: (() -> Void)? { get set }
    /// Whether physical Caps Lock press/release can be observed, which NVDA
    /// key chords need.
    var isPhysicalCapsLockAvailable: Bool { get }
    func start(scope: KeyCaptureScope) -> Bool
    func stop()
    func updateKeyboardRouting(_ configuration: KeyboardRoutingConfiguration)
    func enableLocalCommands(_ enabled: Bool)
    func setLocalCommandHandler(_ handler: @escaping (OabiLocalCommand) -> Void)
}

public extension KeyCaptureManaging {
    func enableLocalCommands(_ enabled: Bool) {}
    func setLocalCommandHandler(_ handler: @escaping (OabiLocalCommand) -> Void) {}
}

@MainActor
public protocol AccessibilityPermissionChecking: AnyObject {
    func isTrusted(prompt: Bool) -> Bool
    func openSystemSettings()
}

@MainActor
public protocol GlobalHotKeyManaging: AnyObject {
    var onToggleRequested: (() -> Void)? { get set }
    var displayName: String { get }
    func register(hotKey: ToggleHotKey)
    func unregister()
}

public protocol RemoteSettingsStoring: AnyObject, Sendable {
    func load() -> RemoteAppSettings
    func save(_ settings: RemoteAppSettings)
}

public struct VoiceOverAnnouncementBridge: AnnouncementPosting {
    public init() {}

    public func post(_ text: String) {
        Task { @MainActor in
            guard let app = NSApp else { return }
            NSAccessibility.post(
                element: app,
                notification: .announcementRequested,
                userInfo: [
                    NSAccessibility.NotificationUserInfoKey.announcement: text,
                    NSAccessibility.NotificationUserInfoKey.priority: NSAccessibilityPriorityLevel.high.rawValue,
                ]
            )
        }
    }
}

/// Plays NVDA's wave files and beeps on the Mac, mirroring NVDA's own
/// `nvwave.playWaveFile` and `tones.beep`: a new wave or beep replaces the
/// one still playing.
@MainActor
public final class SystemRemoteSoundPlayer: RemoteSoundPlaying {
    private let soundDirectories: [URL]
    private var waveURLs: [String: URL]?
    private var wavePlayer: AVAudioPlayer?
    private var cuePlayer: AVAudioPlayer?
    private let toneEngine = AVAudioEngine()
    private let toneNode = AVAudioPlayerNode()
    private let toneFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    private var toneEngineReady = false

    // Older NVDA Remote add-on cue names that NVDA core later renamed.
    private static let aliases = [
        "push_clipboard": "clipboardpush",
        "receive_clipboard": "clipboardreceive",
    ]

    public init(soundDirectories: [URL]) {
        self.soundDirectories = soundDirectories
    }

    /// Where the app bundle keeps the bundled NVDA waves.
    public static var bundledSoundDirectories: [URL] {
        guard let resources = Bundle.main.resourceURL else { return [] }
        return [resources.appendingPathComponent("Sounds", isDirectory: true), resources]
    }

    @discardableResult
    public func playWave(named name: String) -> Bool {
        let key = name.lowercased()
        guard let url = availableWaves()[Self.aliases[key] ?? key] else { return false }
        wavePlayer?.stop()
        wavePlayer = try? AVAudioPlayer(contentsOf: url)
        return wavePlayer?.play() ?? false
    }

    public func playCue(named name: String) {
        guard let url = availableWaves()[name.lowercased()] else { return }
        cuePlayer?.stop()
        cuePlayer = try? AVAudioPlayer(contentsOf: url)
        cuePlayer?.play()
    }

    public func stopRemoteSounds() {
        wavePlayer?.stop()
        toneNode.stop()
    }

    public func playTone(hz: Double, lengthMilliseconds: Double, left: Double, right: Double) {
        guard (1...20_000).contains(hz), (1...5_000).contains(lengthMilliseconds), prepareToneEngine() else { return }
        let sampleRate = toneFormat.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * lengthMilliseconds / 1000)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: toneFormat, frameCapacity: frameCount),
              let channels = buffer.floatChannelData else {
            return
        }
        buffer.frameLength = frameCount
        // NVDA's default beep volume is 50%; a short fade avoids clicks.
        let leftGain = Float(min(max(left, 0), 100) / 100) * 0.5
        let rightGain = Float(min(max(right, 0), 100) / 100) * 0.5
        let fadeFrames = max(1, min(Int(sampleRate * 0.005), Int(frameCount) / 2))
        let step = 2 * Double.pi * hz / sampleRate
        for frame in 0..<Int(frameCount) {
            let fade = Float(min(1, Double(min(frame, Int(frameCount) - 1 - frame)) / Double(fadeFrames)))
            let sample = Float(sin(step * Double(frame))) * fade
            channels[0][frame] = sample * leftGain
            channels[1][frame] = sample * rightGain
        }
        toneNode.stop()
        toneNode.scheduleBuffer(buffer)
        toneNode.play()
    }

    private func prepareToneEngine() -> Bool {
        if !toneEngineReady {
            toneEngine.attach(toneNode)
            toneEngine.connect(toneNode, to: toneEngine.mainMixerNode, format: toneFormat)
            toneEngineReady = true
        }
        if !toneEngine.isRunning {
            do {
                try toneEngine.start()
            } catch {
                return false
            }
        }
        return true
    }

    private func availableWaves() -> [String: URL] {
        if let waveURLs { return waveURLs }
        var found: [String: URL] = [:]
        for directory in soundDirectories {
            let oabi = directory.appendingPathComponent("Oabi", isDirectory: true)
            let cues = (try? FileManager.default.contentsOfDirectory(at: oabi, includingPropertiesForKeys: nil)) ?? []
            for file in cues where file.pathExtension.lowercased() == "wav" {
                found["oabi/" + file.deletingPathExtension().lastPathComponent.lowercased()] = file
            }
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension.lowercased() == "wav" {
                let key = file.deletingPathExtension().lastPathComponent.lowercased()
                if found[key] == nil {
                    found[key] = file
                }
            }
        }
        waveURLs = found
        return found
    }
}

@MainActor
public final class SystemTextSpeaker: TextSpeaking {
    private let synthesizer = AVSpeechSynthesizer()

    public init() {}

    public func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.preferredLanguages.first ?? "en")
        synthesizer.speak(utterance)
    }

    public func pause(_ paused: Bool) {
        if paused { synthesizer.pauseSpeaking(at: .immediate) }
        else { synthesizer.continueSpeaking() }
    }

    public func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

public struct SystemClipboardManager: ClipboardManaging {
    public init() {}

    public func currentString() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    public func setString(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }
}

@MainActor
public final class EventTapKeyCapture: KeyCaptureManaging {
    public var onKeyEvent: ((CapturedKeyEvent) -> Void)?
    public var onCaptureInterrupted: (() -> Void)?
    public var isPhysicalCapsLockAvailable: Bool { capsLockHIDManager != nil }

    private var scope: KeyCaptureScope?
    private var commandsEnabled = false
    private var localCommand: ((OabiLocalCommand) -> Void)?
    private var held: Set<CGKeyCode> = []
    private var consumed: Set<CGKeyCode> = []
    private var deferred: [PendingModifier] = []
    private var forwardedModifiers: [CGKeyCode: UInt16] = [:]
    private var lastFlags: UInt64 = 0
    private var idleCapsLockState: Bool?

    private struct PendingModifier {
        let physical: CGKeyCode
        let mapped: UInt16
        var presses: Int
    }

    private static let commands: [CGKeyCode: OabiLocalCommand] = [
        48: .control, 46: .mic, 3: .file, 119: .clipboard, 115: .mute,
        117: .sas, 121: .disconnect,
    ]
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var capsLockHIDManager: IOHIDManager?
    private var lastHIDCapsLockPressed: Bool?
    private var initialCapsLockState: Bool?
    private var localMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var modifierTracker = ModifierKeyTracker()
    private var keyboardRouting = KeyboardRoutingConfiguration()

    private static let capsLockKeyCode: CGKeyCode = 57

    public init() {}

    public func start(scope: KeyCaptureScope) -> Bool {
        removeMonitors()
        self.scope = scope
        initialCapsLockState = CapsLockLockState.current()
        if capsLockHIDManager == nil { startCapsLockHIDMonitor(prompt: true) }
        let started: Bool
        switch scope {
        case .application:
            started = startLocalMonitor()
        case .session:
            started = startEventTap()
        }
        if !started {
            stop()
        }
        return started
    }

    private func startEventTap() -> Bool {
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let capture = Unmanaged<EventTapKeyCapture>.fromOpaque(userInfo).takeUnretainedValue()
            return capture.handle(event: event, type: type)
        }
        let unmanaged = Unmanaged.passUnretained(self)
        guard let tap = CGEvent.tapCreate(
            // Intercept at the HID layer so keys reach the remote machine before
            // any local app, VoiceOver, or system shortcut sees them.
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: unmanaged.toOpaque()
        ) else {
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func startLocalMonitor() -> Bool {
        guard localMonitor == nil else { return true }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            return self.handle(localEvent: event)
        }
        // Keys held while the app loses focus never deliver their key up here,
        // so the remote side must be told to release everything.
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.interruptCapture()
            }
        }
        return localMonitor != nil
    }

    public func stop() {
        removeMonitors()
        restoreLocalCapsLockState()
        scope = nil
        initialCapsLockState = nil
        consumed.formUnion(held)
        deferred.removeAll()
        forwardedModifiers.removeAll()
        if commandsEnabled {
            _ = startLocalMonitor()
            if keyboardRouting.nvdaKey == .capsLock {
                idleCapsLockState = CapsLockLockState.current()
            } else {
                stopCapsLockHIDMonitor()
                held.remove(Self.capsLockKeyCode)
                consumed.remove(Self.capsLockKeyCode)
            }
        } else {
            stopCapsLockHIDMonitor()
            resetPhysicalKeys()
        }
    }

    public func setLocalCommandHandler(_ handler: @escaping (OabiLocalCommand) -> Void) {
        localCommand = handler
    }

    public func enableLocalCommands(_ enabled: Bool) {
        commandsEnabled = enabled
        if enabled && scope == nil {
            _ = startLocalMonitor()
            if keyboardRouting.nvdaKey == .capsLock && capsLockHIDManager == nil {
                idleCapsLockState = CapsLockLockState.current()
                startCapsLockHIDMonitor(prompt: true)
            }
        } else if !enabled && scope == nil {
            stop()
        }
    }

    private func removeMonitors() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
        }
        runLoopSource = nil
        eventTap = nil
        self.localMonitor = nil
        resignActiveObserver = nil
    }

    public func updateKeyboardRouting(_ configuration: KeyboardRoutingConfiguration) {
        let changed = keyboardRouting.nvdaKey != configuration.nvdaKey
        keyboardRouting = configuration
        if changed && commandsEnabled && scope == nil {
            if configuration.nvdaKey == .capsLock && capsLockHIDManager == nil {
                idleCapsLockState = CapsLockLockState.current()
                startCapsLockHIDMonitor(prompt: true)
            } else if configuration.nvdaKey != .capsLock {
                stopCapsLockHIDMonitor()
            }
        }
    }

    private func resetPhysicalKeys() {
        held.removeAll()
        consumed.removeAll()
        deferred.removeAll()
        forwardedModifiers.removeAll()
        modifierTracker.reset()
        lastHIDCapsLockPressed = nil
        lastFlags = 0
    }

    private func interruptCapture() {
        resetPhysicalKeys()
        onCaptureInterrupted?()
    }

    private func handle(event: CGEvent, type: CGEventType) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            // Events were lost while the tap was disabled, so key state is unknown.
            interruptCapture()
            return Unmanaged.passUnretained(event)
        }
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let consumed = process(
            keyCode: keyCode,
            kind: .init(type),
            flags: event.flags.rawValue,
            eventTime: TimeInterval(event.timestamp) / 1_000_000_000
        )
        return consumed ? nil : Unmanaged.passUnretained(event)
    }

    private func handle(localEvent event: NSEvent) -> NSEvent? {
        let consumed = process(
            keyCode: CGKeyCode(event.keyCode),
            kind: .init(event.type),
            flags: UInt64(event.modifierFlags.rawValue),
            eventTime: event.timestamp
        )
        return consumed ? nil : event
    }

    /// Translates one physical key event and forwards it. Returns whether the
    /// event should be swallowed locally.
    private func process(keyCode: CGKeyCode, kind: KeyEventKind?, flags: UInt64, eventTime: TimeInterval) -> Bool {
        guard let kind else { return false }
        lastFlags = flags
        if keyCode == Self.capsLockKeyCode, kind == .flagsChanged {
            return processCapsLockFlagsChanged(eventTime: eventTime)
        }
        guard let mappedKey = MacVirtualKeyMapper.windowsVirtualKey(for: keyCode, modifierMapping: keyboardRouting.modifierMapping) else {
            return false
        }
        let pressed: Bool
        switch kind {
        case .keyDown:
            pressed = true
        case .keyUp:
            pressed = false
        case .flagsChanged:
            guard let modifierPressed = modifierTracker.update(keyCode: keyCode, flags: flags) else {
                return false
            }
            pressed = modifierPressed
        }
        let isToggleHotKey = kind != .flagsChanged
            && keyboardRouting.toggleHotKey.matches(keyCode: UInt16(keyCode), modifiers: CGEventFlags(rawValue: flags))
        return route(physical: keyCode, mapped: mappedKey, pressed: pressed,
                     flags: flags, isToggleHotKey: isToggleHotKey, time: eventTime)
    }

    private func isShortcutModifier(_ code: CGKeyCode) -> Bool {
        code == keyboardRouting.nvdaKey.macCode || code == 58 || code == 61
    }

    private func route(physical: CGKeyCode, mapped: UInt16, pressed: Bool,
                       flags: UInt64, isToggleHotKey: Bool, time: TimeInterval) -> Bool {
        let wasHeld = held.contains(physical)
        if pressed { held.insert(physical) } else { held.remove(physical) }
        if consumed.contains(physical) {
            if !pressed { consumed.remove(physical) }
            return true
        }

        let modifiers = CGEventFlags(rawValue: flags)
        let alt = modifiers.contains(.maskAlternate) || held.contains(58) || held.contains(61)
        let extra = !modifiers.intersection([.maskControl, .maskShift, .maskCommand]).isEmpty
        if commandsEnabled, pressed, !wasHeld, alt, !extra,
           held.contains(keyboardRouting.nvdaKey.macCode),
           let command = Self.commands[physical] {
            consumed.insert(physical)
            if scope == nil, keyboardRouting.nvdaKey == .capsLock, let idleCapsLockState {
                CapsLockLockState.set(idleCapsLockState)
            }
            for code in held.filter({ isShortcutModifier($0) }) {
                consumed.insert(code)
                deferred.removeAll { $0.physical == code }
                if let key = forwardedModifiers.removeValue(forKey: code) {
                    emit(vkCode: key, pressed: false, isToggleHotKey: false, eventTime: time)
                }
            }
            Task { [weak self] in
                if let self, self.commandsEnabled { self.localCommand?(command) }
            }
            return true
        }

        guard scope != nil else { return false }
        if commandsEnabled, isShortcutModifier(physical), pressed, forwardedModifiers[physical] == nil {
            if let index = deferred.firstIndex(where: { $0.physical == physical }) {
                deferred[index].presses += 1
            } else {
                deferred.append(.init(physical: physical, mapped: mapped, presses: 1))
            }
            return true
        }
        if pressed || deferred.contains(where: { $0.physical == physical }) { flushModifiers(time: time) }
        if !pressed { forwardedModifiers.removeValue(forKey: physical) }
        emit(vkCode: mapped, pressed: pressed, isToggleHotKey: isToggleHotKey, eventTime: time)
        return true
    }

    private func flushModifiers(time: TimeInterval) {
        for modifier in deferred {
            forwardedModifiers[modifier.physical] = modifier.mapped
            for _ in 0..<modifier.presses {
                emit(vkCode: modifier.mapped, pressed: true, isToggleHotKey: false, eventTime: time)
            }
        }
        deferred.removeAll(keepingCapacity: true)
    }

    private func processCapsLockFlagsChanged(eventTime: TimeInterval) -> Bool {
        // The HID monitor reports the real press and release; the flagsChanged
        // event only reflects the local lock toggle, so swallow it.
        if capsLockHIDManager != nil {
            return scope != nil || consumed.contains(Self.capsLockKeyCode)
        }
        guard scope != nil else { return false }
        // Without Input Monitoring access macOS only reports a lock toggle per
        // press, so the best we can do is a standalone NVDA key tap.
        guard let mappedKey = MacVirtualKeyMapper.windowsVirtualKey(for: Self.capsLockKeyCode, modifierMapping: keyboardRouting.modifierMapping) else {
            return false
        }
        emit(vkCode: mappedKey, pressed: true, isToggleHotKey: false, eventTime: eventTime)
        emit(vkCode: mappedKey, pressed: false, isToggleHotKey: false, eventTime: eventTime)
        return true
    }

    private func emit(vkCode: UInt16, pressed: Bool, isToggleHotKey: Bool, eventTime: TimeInterval) {
        onKeyEvent?(.init(
            vkCode: vkCode,
            scanCode: MacVirtualKeyMapper.windowsScanCode(for: vkCode),
            extended: MacVirtualKeyMapper.isExtended(vkCode: vkCode),
            pressed: pressed,
            isToggleHotKey: isToggleHotKey,
            eventTime: eventTime
        ))
    }

    private func startCapsLockHIDMonitor(prompt: Bool) {
        stopCapsLockHIDMonitor()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

        let keyboard = createHIDMatchingDictionary(usagePage: kHIDPage_GenericDesktop, usage: kHIDUsage_GD_Keyboard)
        let keypad = createHIDMatchingDictionary(usagePage: kHIDPage_GenericDesktop, usage: kHIDUsage_GD_Keypad)
        IOHIDManagerSetDeviceMatchingMultiple(manager, [keyboard, keypad] as CFArray)

        let callback: IOHIDValueCallback = { context, _, _, value in
            guard let context else { return }
            let capture = Unmanaged<EventTapKeyCapture>.fromOpaque(context).takeUnretainedValue()
            capture.handleCapsLockHIDValue(value)
        }
        IOHIDManagerRegisterInputValueCallback(manager, callback, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            // Reading physical Caps Lock press/release needs Input Monitoring access.
            if prompt { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
            return
        }

        capsLockHIDManager = manager
    }

    private func stopCapsLockHIDMonitor() {
        guard let manager = capsLockHIDManager else { return }
        IOHIDManagerRegisterInputValueCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        capsLockHIDManager = nil
        lastHIDCapsLockPressed = nil
    }

    private func createHIDMatchingDictionary(usagePage: Int, usage: Int) -> CFDictionary {
        [
            kIOHIDDeviceUsagePageKey as String: NSNumber(value: usagePage),
            kIOHIDDeviceUsageKey as String: NSNumber(value: usage),
        ] as CFDictionary
    }

    private func handleCapsLockHIDValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == kHIDPage_KeyboardOrKeypad,
              IOHIDElementGetUsage(element) == kHIDUsage_KeyboardCapsLock else {
            return
        }
        let pressed = IOHIDValueGetIntegerValue(value) != 0
        if lastHIDCapsLockPressed == pressed {
            return
        }
        lastHIDCapsLockPressed = pressed
        if !pressed {
            // Caps Lock belongs to the remote NVDA key while controlling, so undo
            // the lock toggle macOS applied locally.
            restoreLocalCapsLockState()
            if scope == nil {
                if consumed.contains(Self.capsLockKeyCode), let idleCapsLockState {
                    CapsLockLockState.set(idleCapsLockState)
                } else {
                    idleCapsLockState = CapsLockLockState.current()
                }
            }
        }

        // The HID monitor is global; in app-only scope only forward while focused.
        if scope != .session, NSApp?.isActive != true {
            return
        }
        guard let mappedKey = MacVirtualKeyMapper.windowsVirtualKey(for: Self.capsLockKeyCode, modifierMapping: keyboardRouting.modifierMapping) else {
            return
        }
        _ = route(physical: Self.capsLockKeyCode, mapped: mappedKey, pressed: pressed, flags: lastFlags,
                  isToggleHotKey: false, time: ProcessInfo.processInfo.systemUptime)
    }

    private func restoreLocalCapsLockState() {
        guard let initialCapsLockState, CapsLockLockState.current() != initialCapsLockState else { return }
        CapsLockLockState.set(initialCapsLockState)
    }
}

enum KeyEventKind: Equatable {
    case keyDown
    case keyUp
    case flagsChanged

    init?(_ type: CGEventType) {
        switch type {
        case .keyDown: self = .keyDown
        case .keyUp: self = .keyUp
        case .flagsChanged: self = .flagsChanged
        default: return nil
        }
    }

    init?(_ type: NSEvent.EventType) {
        switch type {
        case .keyDown: self = .keyDown
        case .keyUp: self = .keyUp
        case .flagsChanged: self = .flagsChanged
        default: return nil
        }
    }
}

/// Derives press/release for individual left/right modifier keys from
/// flagsChanged events. The device-independent flags (e.g. `.maskShift`) stay
/// set while either side is held, so they cannot tell which side was released.
struct ModifierKeyTracker {
    private struct Masks {
        let device: UInt64
        let independent: UInt64
    }

    // Device-dependent bits from IOKit's NX_DEVICE*KEYMASK.
    private static let masks: [CGKeyCode: Masks] = [
        59: .init(device: 0x0000_0001, independent: CGEventFlags.maskControl.rawValue),
        62: .init(device: 0x0000_2000, independent: CGEventFlags.maskControl.rawValue),
        56: .init(device: 0x0000_0002, independent: CGEventFlags.maskShift.rawValue),
        60: .init(device: 0x0000_0004, independent: CGEventFlags.maskShift.rawValue),
        55: .init(device: 0x0000_0008, independent: CGEventFlags.maskCommand.rawValue),
        54: .init(device: 0x0000_0010, independent: CGEventFlags.maskCommand.rawValue),
        58: .init(device: 0x0000_0020, independent: CGEventFlags.maskAlternate.rawValue),
        61: .init(device: 0x0000_0040, independent: CGEventFlags.maskAlternate.rawValue),
    ]
    private static let allDeviceMasks: UInt64 = masks.values.reduce(0) { $0 | $1.device }

    private var pressedKeys: Set<CGKeyCode> = []

    /// Returns the new pressed state when it changed, or nil when the event
    /// does not change this modifier (or the key is not a modifier).
    mutating func update(keyCode: CGKeyCode, flags: UInt64) -> Bool? {
        guard let masks = Self.masks[keyCode] else { return nil }
        let wasPressed = pressedKeys.contains(keyCode)
        let isPressed: Bool
        if flags & Self.allDeviceMasks != 0 || flags & masks.independent == 0 {
            isPressed = flags & masks.device != 0
        } else {
            // Some keyboards and synthetic events omit the device bits; each
            // flagsChanged for the key then means its state flipped.
            isPressed = !wasPressed
        }
        guard isPressed != wasPressed else { return nil }
        if isPressed {
            pressedKeys.insert(keyCode)
        } else {
            pressedKeys.remove(keyCode)
        }
        return isPressed
    }

    mutating func reset() {
        pressedKeys.removeAll()
    }
}

/// Reads and sets the local Caps Lock lock state (the LED/typing state).
enum CapsLockLockState {
    private static func withConnection<T>(_ body: (io_connect_t) -> T?) -> T? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return nil
        }
        defer { IOServiceClose(connect) }
        return body(connect)
    }

    static func current() -> Bool? {
        withConnection { connect in
            var state = false
            guard IOHIDGetModifierLockState(connect, Int32(kIOHIDCapsLockState), &state) == KERN_SUCCESS else {
                return nil
            }
            return state
        }
    }

    static func set(_ enabled: Bool) {
        _ = withConnection { connect -> Bool? in
            IOHIDSetModifierLockState(connect, Int32(kIOHIDCapsLockState), enabled) == KERN_SUCCESS
        }
    }
}

@MainActor
public final class AccessibilityPermissionManager: AccessibilityPermissionChecking {
    public init() {}

    public func isTrusted(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}

@MainActor
public final class CarbonGlobalHotKeyManager: GlobalHotKeyManaging {
    public var onToggleRequested: (() -> Void)?
    public private(set) var displayName = GlobalToggleHotKeyOption.controlShiftCommandR.displayName

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: OSType(0x564F5244), id: 1)

    public init() {}

    public func register(hotKey: ToggleHotKey) {
        unregister()
        displayName = hotKey.displayName
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let userData, let event else { return noErr }
            let manager = Unmanaged<CarbonGlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr, hotKeyID.id == manager.hotKeyID.id else { return noErr }
            manager.onToggleRequested?()
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        RegisterEventHotKey(hotKey.keyCode, hotKey.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
    }
}

public final class UserDefaultsRemoteSettingsStore: RemoteSettingsStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(defaults: UserDefaults = .standard, key: String = "vo_nvda_remote_settings") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> RemoteAppSettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? decoder.decode(RemoteAppSettings.self, from: data) else {
            return RemoteAppSettings()
        }
        return settings
    }

    public func save(_ settings: RemoteAppSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

enum MacVirtualKeyMapper {
    private static let nonModifierMapping: [CGKeyCode: UInt16] = [
        0: 0x41, 1: 0x53, 2: 0x44, 3: 0x46, 4: 0x48, 5: 0x47,
        6: 0x5A, 7: 0x58, 8: 0x43, 9: 0x56, 11: 0x42, 12: 0x51,
        13: 0x57, 14: 0x45, 15: 0x52, 16: 0x59, 17: 0x54, 18: 0x31,
        19: 0x32, 20: 0x33, 21: 0x34, 22: 0x36, 23: 0x35, 24: 0xBB,
        25: 0x39, 26: 0x37, 27: 0xBD, 28: 0x38, 29: 0x30, 30: 0xDD,
        31: 0x4F, 32: 0x55, 33: 0xDB, 34: 0x49, 35: 0x50, 36: 0x0D, 37: 0x4C,
        38: 0x4A, 39: 0xDE, 40: 0x4B, 41: 0xBA, 42: 0xDC, 43: 0xBC,
        44: 0xBF, 45: 0x4E, 46: 0x4D, 47: 0xBE, 48: 0x09, 49: 0x20, 50: 0xC0,
        51: 0x08, 53: 0x1B, 57: 0x14, 65: 0x6E,
        67: 0x6A, 69: 0x6B, 71: 0x90, 75: 0x6F, 76: 0x0D, 78: 0x6D,
        79: 0x7C, 80: 0x7D, 81: 0x6C, 82: 0x60, 83: 0x61, 84: 0x62, 85: 0x63, 86: 0x64,
        87: 0x65, 88: 0x66, 89: 0x67, 91: 0x68, 92: 0x69, 96: 0x74,
        97: 0x75, 98: 0x76, 99: 0x72, 100: 0x77, 101: 0x78, 103: 0x7A,
        109: 0x79, 111: 0x7B, 114: 0x2D, 115: 0x24, 116: 0x21, 117: 0x2E, 118: 0x73, 119: 0x23,
        120: 0x71, 121: 0x22, 122: 0x70, 123: 0x25, 124: 0x27, 125: 0x28,
        126: 0x26
    ]

    private static let windowsScanCodes: [UInt16: UInt16] = [
        0x08: 0x0E, 0x09: 0x0F, 0x0D: 0x1C, 0x14: 0x3A, 0x1B: 0x01, 0x20: 0x39,
        0x21: 0x49, 0x22: 0x51, 0x23: 0x4F, 0x24: 0x47, 0x25: 0x4B, 0x26: 0x48,
        0x27: 0x4D, 0x28: 0x50, 0x2D: 0x52, 0x2E: 0x53, 0x30: 0x0B, 0x31: 0x02, 0x32: 0x03,
        0x33: 0x04, 0x34: 0x05, 0x35: 0x06, 0x36: 0x07, 0x37: 0x08, 0x38: 0x09,
        0x39: 0x0A, 0x41: 0x1E, 0x42: 0x30, 0x43: 0x2E, 0x44: 0x20, 0x45: 0x12,
        0x46: 0x21, 0x47: 0x22, 0x48: 0x23, 0x49: 0x17, 0x4A: 0x24, 0x4B: 0x25,
        0x4C: 0x26, 0x4D: 0x32, 0x4E: 0x31, 0x4F: 0x18, 0x50: 0x19, 0x51: 0x10,
        0x52: 0x13, 0x53: 0x1F, 0x54: 0x14, 0x55: 0x16, 0x56: 0x2F, 0x57: 0x11,
        0x58: 0x2D, 0x59: 0x15, 0x5A: 0x2C, 0x5B: 0x5B, 0x5C: 0x5C, 0x5D: 0x5D,
        0x60: 0x52, 0x61: 0x4F, 0x62: 0x50, 0x63: 0x51, 0x64: 0x4B, 0x65: 0x4C,
        0x66: 0x4D, 0x67: 0x47, 0x68: 0x48, 0x69: 0x49, 0x6A: 0x37, 0x6B: 0x4E,
        0x6C: 0x1C, 0x6D: 0x4A, 0x6E: 0x53, 0x6F: 0x35,
        0x70: 0x3B, 0x71: 0x3C, 0x72: 0x3D, 0x73: 0x3E, 0x74: 0x3F, 0x75: 0x40, 0x76: 0x41, 0x77: 0x42,
        0x78: 0x43, 0x79: 0x44, 0x7A: 0x57, 0x7B: 0x58, 0x7C: 0x46, 0x7D: 0x53,
        0x90: 0x45, 0xA0: 0x2A, 0xA1: 0x36, 0xA2: 0x1D, 0xA3: 0x1D, 0xA4: 0x38, 0xA5: 0x38,
        0xBA: 0x27, 0xBB: 0x0D, 0xBC: 0x33, 0xBD: 0x0C, 0xBE: 0x34, 0xBF: 0x35,
        0xC0: 0x29, 0xDB: 0x1A, 0xDC: 0x2B, 0xDD: 0x1B, 0xDE: 0x28
    ]

    static func windowsVirtualKey(for keyCode: CGKeyCode, modifierMapping: RemoteModifierMapping = .default) -> UInt16? {
        if let modifierTarget = modifierMapping.target(for: keyCode) {
            return modifierTarget.vkCode
        }
        return nonModifierMapping[keyCode]
    }

    static func windowsScanCode(for vkCode: UInt16) -> UInt16? {
        windowsScanCodes[vkCode]
    }

    static func isExtended(vkCode: UInt16) -> Bool {
        switch vkCode {
        case 0x5B, 0x5C, 0x5D, 0x90, 0xA3, 0xA5, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2D, 0x2E, 0x6F:
            return true
        default:
            return false
        }
    }
}

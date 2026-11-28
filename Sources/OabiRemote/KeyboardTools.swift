import AppKit
@preconcurrency import ApplicationServices
import MacRemoteCore
import SwiftUI

@MainActor
struct KeyCalibrationSheet: View {
    @ObservedObject var controller: RemoteSessionController
    @Environment(\.dismiss) private var dismiss

    @StateObject private var monitor = CalibrationEventTapMonitor()
    @State private var isListening = false
    @State private var modifierState: [UInt16: Bool] = [:]
    @State private var records: [CalibrationRecord] = []
    @State private var normalizedRecords: [CalibrationRecord] = []
    @State private var lastAnnouncement = OabiText.mac("No keys captured yet", "ยังไม่ได้จับคีย์")
    @State private var lastNormalizedAnnouncement = OabiText.mac("No normalized detection yet", "ยังไม่มีผลการแปลคีย์")
    @State private var logicalCapsLockArmed = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(OabiText.mac("Press combos such as Caps Lock plus T, Caps Lock plus F12, or plain F12. The app will announce what it detects and keep a short event log below.", "ลองกด Caps Lock+T, Caps Lock+F12 หรือ F12 แอปจะอ่านคีย์ที่จับได้และแสดงในบันทึกด้านล่าง"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button(isListening ? OabiText.mac("Stop Listening", "หยุดจับคีย์") : OabiText.mac("Start Listening", "เริ่มจับคีย์")) {
                        if isListening {
                            stopListening(announce: true)
                        } else {
                            startListening(announce: true)
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button(OabiText.mac("Speak Instructions", "อ่านคำแนะนำ")) {
                        announce(OabiText.mac("Calibration ready. Press your test combo now.", "พร้อมทดสอบแล้ว ลองกดคีย์พร้อมกัน"))
                    }

                    Button(OabiText.mac("Clear Log", "ล้างบันทึก")) {
                        records.removeAll(keepingCapacity: false)
                        normalizedRecords.removeAll(keepingCapacity: false)
                        logicalCapsLockArmed = false
                        lastAnnouncement = OabiText.mac("Log cleared", "ล้างบันทึกแล้ว")
                        lastNormalizedAnnouncement = OabiText.mac("Log cleared", "ล้างบันทึกแล้ว")
                    }

                    Button(OabiText.mac("Copy Log", "คัดลอกบันทึก")) {
                        copyLogToClipboard()
                    }
                    .disabled(records.isEmpty)
                }

                if !controller.snapshot.accessibilityTrusted {
                    Label(OabiText.mac("Global key capture for calibration works best after granting Accessibility access.", "อนุญาตการช่วยการเข้าถึงเพื่อจับคีย์ทั้งระบบระหว่างทดสอบ"), systemImage: "hand.raised.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }

                GroupBox(OabiText.mac("Latest Detection", "ผลล่าสุด")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(OabiText.mac("Raw", "คีย์ที่จับได้") + " · " + lastAnnouncement)
                        Text(OabiText.mac("Normalized", "ผลการแปลคีย์") + " · " + lastNormalizedAnnouncement)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox(OabiText.mac("Recent Key Events", "เหตุการณ์คีย์ล่าสุด")) {
                    if records.isEmpty {
                        ContentUnavailableView {
                            Label(OabiText.mac("Waiting For Input", "กำลังรอการกดคีย์"), systemImage: "keyboard")
                        } description: {
                            Text(OabiText.mac("Start listening, then press key combinations while this window stays frontmost.", "เริ่มจับคีย์แล้วลองกดคีย์พร้อมกันขณะอยู่ในหน้าต่างนี้"))
                        }
                    } else {
                        List(records) { record in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.message)
                                Text(record.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                GroupBox(OabiText.mac("Normalized Event Log", "บันทึกผลการแปลคีย์")) {
                    if normalizedRecords.isEmpty {
                        ContentUnavailableView {
                            Label(OabiText.mac("Waiting For Normalized Input", "กำลังรอผลการแปลคีย์"), systemImage: "waveform.path.ecg")
                        } description: {
                            Text(OabiText.mac("Normalized detections appear here after the app applies the same Caps Lock interpretation used by the controller.", "แสดงผลเมื่อแอปแปล Caps Lock ด้วยกฎเดียวกับการควบคุมระยะไกล"))
                        }
                    } else {
                        List(normalizedRecords) { record in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.message)
                                Text(record.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
            .navigationTitle(OabiText.mac("Key Calibration", "ทดสอบการจับคีย์"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(OabiText.mac("Close", "ปิด")) {
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 620, minHeight: 500)
        .onAppear {
            monitor.onEvent = { event in
                handle(event)
            }
            startListening(announce: true)
        }
        .onDisappear {
            stopListening(announce: false)
            monitor.onEvent = nil
        }
    }

    private func startListening(announce: Bool) {
        guard !isListening else {
            if announce {
                self.announce(OabiText.mac("Calibration is already listening.", "กำลังจับคีย์เพื่อทดสอบอยู่แล้ว"))
            }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.keyWindow ?? NSApp.windows.first {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(nil)
        }
        isListening = monitor.start()
        if announce {
            self.announce(isListening ? OabiText.mac("Calibration ready. Press your test combo now.", "พร้อมทดสอบแล้ว ลองกดคีย์พร้อมกัน") : OabiText.mac("Calibration could not start. Grant Accessibility access and try again.", "เริ่มทดสอบไม่ได้ อนุญาตการช่วยการเข้าถึงแล้วลองอีกครั้ง"))
        }
    }

    private func stopListening(announce: Bool) {
        monitor.stop()
        modifierState.removeAll(keepingCapacity: false)
        logicalCapsLockArmed = false
        isListening = false
        if announce {
            self.announce(OabiText.mac("Calibration stopped.", "หยุดทดสอบแล้ว"))
        }
    }

    private func handle(_ event: CalibrationKeyEvent) {
        switch event.type {
        case .flagsChanged:
            handleFlagsChanged(event)
        case .keyDown:
            guard !event.isRepeat else { return }
            handleKeyDown(event)
        case .keyUp:
            handleKeyUp(event)
        default:
            break
        }
    }

    private func handleFlagsChanged(_ event: CalibrationKeyEvent) {
        guard let flag = modifierFlag(for: event.keyCode), let name = keyName(for: event) else { return }
        let isPressed = event.flags.contains(flag)
        let previous = modifierState[event.keyCode] ?? false
        guard previous != isPressed else { return }
        modifierState[event.keyCode] = isPressed
        let phrase = name + " " + (isPressed ? OabiText.mac("down", "กด") : OabiText.mac("up", "ปล่อย"))
        record(phrase, announce: phrase)
        if event.keyCode == 57 {
            logicalCapsLockArmed = true
            recordNormalized(OabiText.mac("Caps Lock armed", "กด Caps Lock แล้ว"), announce: nil)
        }
    }

    private func handleKeyDown(_ event: CalibrationKeyEvent) {
        guard let name = keyName(for: event) else { return }
        let modifiers = activeModifierNames()
        let phrase = modifiers.isEmpty ? name : (modifiers + [name]).joined(separator: OabiText.mac(" plus ", " ร่วมกับ "))
        record(OabiText.mac("Down", "กด") + " · " + phrase, announce: phrase)

        let normalizedModifiers = normalizedModifierNames()
        let normalizedPhrase = normalizedModifiers.isEmpty ? name : (normalizedModifiers + [name]).joined(separator: OabiText.mac(" plus ", " ร่วมกับ "))
        recordNormalized(OabiText.mac("Down", "กด") + " · " + normalizedPhrase, announce: nil)
    }

    private func handleKeyUp(_ event: CalibrationKeyEvent) {
        guard let name = keyName(for: event) else { return }
        record(OabiText.mac("Up", "ปล่อย") + " · " + name, announce: nil)
        recordNormalized(OabiText.mac("Up", "ปล่อย") + " · " + name, announce: nil)
        if !isModifierKey(event.keyCode) {
            logicalCapsLockArmed = false
        }
    }

    private func activeModifierNames() -> [String] {
        modifierState
            .filter { $0.value }
            .keys
            .sorted()
            .compactMap { keyName(forKeyCode: $0) }
    }

    private func normalizedModifierNames() -> [String] {
        var names = activeModifierNames().filter { $0 != "Caps Lock" }
        if logicalCapsLockArmed {
            names.insert("Caps Lock", at: 0)
        }
        return names
    }

    private func keyName(for event: CalibrationKeyEvent) -> String? {
        keyName(forKeyCode: event.keyCode, characters: event.characters)
    }

    private func keyName(forKeyCode keyCode: UInt16, characters: String? = nil) -> String? {
        switch keyCode {
        case 57:
            return "Caps Lock"
        case 56, 60:
            return "Shift"
        case 59, 62:
            return "Control"
        case 58, 61:
            return "Option"
        case 55, 54:
            return "Command"
        case 48:
            return "Tab"
        case 36:
            return "Return"
        case 51:
            return "Delete"
        case 117:
            return "Forward Delete"
        case 53:
            return "Escape"
        case 114:
            return OabiText.get("insert_key")
        case 122:
            return "F1"
        case 120:
            return "F2"
        case 99:
            return "F3"
        case 118:
            return "F4"
        case 96:
            return "F5"
        case 97:
            return "F6"
        case 98:
            return "F7"
        case 100:
            return "F8"
        case 101:
            return "F9"
        case 109:
            return "F10"
        case 103:
            return "F11"
        case 111:
            return "F12"
        case 123:
            return OabiText.mac("Left Arrow", "ลูกศรซ้าย")
        case 124:
            return OabiText.mac("Right Arrow", "ลูกศรขวา")
        case 125:
            return OabiText.mac("Down Arrow", "ลูกศรลง")
        case 126:
            return OabiText.mac("Up Arrow", "ลูกศรขึ้น")
        default:
            if let characters, let scalar = characters.trimmingCharacters(in: .whitespacesAndNewlines).first {
                return String(scalar).uppercased()
            }
            return OabiText.mac("Key", "คีย์") + " " + String(keyCode)
        }
    }

    private func modifierFlag(for keyCode: UInt16) -> CGEventFlags? {
        switch keyCode {
        case 57:
            return .maskAlphaShift
        case 56, 60:
            return .maskShift
        case 59, 62:
            return .maskControl
        case 58, 61:
            return .maskAlternate
        case 55, 54:
            return .maskCommand
        default:
            return nil
        }
    }

    private func isModifierKey(_ keyCode: UInt16) -> Bool {
        modifierFlag(for: keyCode) != nil
    }

    private func record(_ message: String, announce: String?) {
        lastAnnouncement = announce ?? message
        records.insert(.init(message: message), at: 0)
        records = Array(records.prefix(40))
        if let announce {
            self.announce(announce)
        }
    }

    private func recordNormalized(_ message: String, announce: String?) {
        lastNormalizedAnnouncement = announce ?? message
        normalizedRecords.insert(.init(message: message), at: 0)
        normalizedRecords = Array(normalizedRecords.prefix(40))
        if let announce {
            self.announce(announce)
        }
    }

    private func announce(_ text: String) {
        controller.speakDiagnostic(text)
    }

    private func copyLogToClipboard() {
        let rawLines = records.map { record in
            let time = record.timestamp.formatted(date: .omitted, time: .standard)
            return OabiText.mac("Raw", "คีย์ที่จับได้") + " · \(record.message) \(time)"
        }
        let normalizedLines = normalizedRecords.map { record in
            let time = record.timestamp.formatted(date: .omitted, time: .standard)
            return OabiText.mac("Normalized", "ผลการแปลคีย์") + " · \(record.message) \(time)"
        }
        let payload = (rawLines + normalizedLines).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(payload, forType: .string)
        announce(OabiText.mac("Calibration log copied.", "คัดลอกบันทึกการทดสอบแล้ว"))
    }
}

private struct CalibrationRecord: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let message: String
}

private struct CalibrationKeyEvent: Equatable {
    let type: CGEventType
    let keyCode: UInt16
    let flags: CGEventFlags
    let characters: String?
    let isRepeat: Bool
}

@MainActor
private final class CalibrationEventTapMonitor: ObservableObject {
    var onEvent: ((CalibrationKeyEvent) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var fallbackGlobalMonitor: Any?
    private var lastSignature: CalibrationEventSignature?

    func start() -> Bool {
        stop()
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<CalibrationEventTapMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            monitor.handle(event: event, type: type)
            return Unmanaged.passUnretained(event)
        }
        let unmanaged = Unmanaged.passUnretained(self)
        if let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: callback,
            userInfo: unmanaged.toOpaque()
        ) {
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            self.tap = tap
            self.source = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }

        fallbackGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            self?.handleFallback(event)
        }
        return fallbackGlobalMonitor != nil
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let fallbackGlobalMonitor {
            NSEvent.removeMonitor(fallbackGlobalMonitor)
        }
        tap = nil
        source = nil
        fallbackGlobalMonitor = nil
        lastSignature = nil
    }

    private func handle(event: CGEvent, type: CGEventType) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let signature = CalibrationEventSignature(type: type.rawValue, keyCode: keyCode, timestampBucket: Int(event.timestamp / 10_000_000))
        guard signature != lastSignature else { return }
        lastSignature = signature
        let payload = CalibrationKeyEvent(
            type: type,
            keyCode: keyCode,
            flags: event.flags,
            characters: nil,
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        )
        onEvent?(payload)
    }

    private func handleFallback(_ event: NSEvent) {
        let type: CGEventType
        switch event.type {
        case .keyDown:
            type = .keyDown
        case .keyUp:
            type = .keyUp
        case .flagsChanged:
            type = .flagsChanged
        default:
            return
        }
        let signature = CalibrationEventSignature(type: type.rawValue, keyCode: event.keyCode, timestampBucket: Int(event.timestamp * 100))
        guard signature != lastSignature else { return }
        lastSignature = signature
        let payload = CalibrationKeyEvent(
            type: type,
            keyCode: event.keyCode,
            flags: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)),
            characters: event.charactersIgnoringModifiers,
            isRepeat: event.isARepeat
        )
        onEvent?(payload)
    }
}

private struct CalibrationEventSignature: Equatable {
    let type: UInt32
    let keyCode: UInt16
    let timestampBucket: Int
}

@MainActor
struct KeymapEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draftMapping: RemoteModifierMapping

    private let onSave: @MainActor (RemoteModifierMapping) -> Void

    init(initialMapping: RemoteModifierMapping, onSave: @escaping @MainActor (RemoteModifierMapping) -> Void) {
        _draftMapping = State(initialValue: initialMapping)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(KeymapSlot.allCases) { slot in
                    Picker(slot.displayName, selection: Binding(
                        get: { currentTarget(for: slot) }, set: { setTarget($0, for: slot) }
                    )) {
                        ForEach(RemoteModifierTarget.allCases, id: \.self) { target in
                            Text(target.displayName).tag(target)
                        }
                    }
                }
            }
            .navigationTitle(OabiText.mac("Custom Keymap", "กำหนดการแมปปุ่ม"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(OabiText.mac("Cancel", "ยกเลิก")) {
                        dismiss()
                    }
                }
                ToolbarItem {
                    Button(OabiText.mac("Reset Default", "คืนค่าเริ่มต้น")) {
                        draftMapping = .default
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(OabiText.mac("Save", "บันทึก")) {
                        onSave(draftMapping)
                        dismiss()
                    }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
    }

    private func currentTarget(for slot: KeymapSlot) -> RemoteModifierTarget {
        switch slot {
        case .leftControl:
            draftMapping.leftControl
        case .rightControl:
            draftMapping.rightControl
        case .leftOption:
            draftMapping.leftOption
        case .rightOption:
            draftMapping.rightOption
        case .leftCommand:
            draftMapping.leftCommand
        case .rightCommand:
            draftMapping.rightCommand
        case .leftShift:
            draftMapping.leftShift
        case .rightShift:
            draftMapping.rightShift
        }
    }

    private func setTarget(_ target: RemoteModifierTarget, for slot: KeymapSlot) {
        switch slot {
        case .leftControl:
            draftMapping.leftControl = target
        case .rightControl:
            draftMapping.rightControl = target
        case .leftOption:
            draftMapping.leftOption = target
        case .rightOption:
            draftMapping.rightOption = target
        case .leftCommand:
            draftMapping.leftCommand = target
        case .rightCommand:
            draftMapping.rightCommand = target
        case .leftShift:
            draftMapping.leftShift = target
        case .rightShift:
            draftMapping.rightShift = target
        }
    }
}

private enum KeymapSlot: CaseIterable, Identifiable {
    case leftControl
    case rightControl
    case leftOption
    case rightOption
    case leftCommand
    case rightCommand
    case leftShift
    case rightShift

    var id: Self { self }

    var displayName: String {
        switch self {
        case .leftControl:
            OabiText.mac("Control Left", "Control ซ้าย")
        case .rightControl:
            OabiText.mac("Control Right", "Control ขวา")
        case .leftOption:
            OabiText.mac("Option Left", "Option ซ้าย")
        case .rightOption:
            OabiText.mac("Option Right", "Option ขวา")
        case .leftCommand:
            OabiText.mac("Command Left", "Command ซ้าย")
        case .rightCommand:
            OabiText.mac("Command Right", "Command ขวา")
        case .leftShift:
            OabiText.mac("Shift Left", "Shift ซ้าย")
        case .rightShift:
            OabiText.mac("Shift Right", "Shift ขวา")
        }
    }
}


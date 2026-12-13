import Foundation
import MacRemoteCore
import SwiftUI

@MainActor
struct ContentView: View {
    @ObservedObject var controller: RemoteSessionController

    @State private var key = ""
    @State private var privacy: OabiPrivacy = .control
    @State private var showingEventLog = false
    @State private var showingKeymap = false
    @State private var showingCalibration = false

    var body: some View {
        Form {
            if controller.activeConfiguration == nil {
                connection
            } else {
                session
            }
            settings
            tools
        }
        .formStyle(.grouped)
        .alert(item: $controller.dialog) { item in alert(item) }
        .onChange(of: controller.dialog?.id) { _, id in
            // a question can't be seen or answered behind one of these sheets
            if id != nil {
                showingEventLog = false
                showingKeymap = false
                showingCalibration = false
            }
        }
        .sheet(isPresented: $showingEventLog) { EventLogView(controller: controller) }
        .sheet(isPresented: $showingKeymap) {
            KeymapEditorSheet(initialMapping: controller.snapshot.modifierMapping, onSave: controller.setModifierMapping)
        }
        .sheet(isPresented: $showingCalibration) { KeyCalibrationSheet(controller: controller) }
    }

    private var connection: some View {
        Section {
            SecureField(OabiText.get("key_label"), text: Binding(get: { key }, set: { value in
                if value.utf8.count <= 128 {
                    key = value
                } else {
                    controller.showKeyError("key_too_long")
                }
            }))
            Picker(OabiText.get("privacy_label"), selection: $privacy) {
                ForEach(OabiPrivacy.allCases, id: \.self) { choice in
                    Text(choice.choice).tag(choice)
                }
            }
            Button(OabiText.get("connect")) {
                let entered = key
                if RemoteSessionController.keyError(entered) == nil { key = "" }
                Task { await controller.connect(key: entered, privacy: privacy) }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var session: some View {
        Section {
            Text(status)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if controller.hasComputer {
                Button(OabiText.get(controlling ? "control_stop" : "control_start")) { controller.toggleControl() }
                    .buttonStyle(.borderedProminent)
                if controller.micAvailable {
                    Button(OabiText.get(controller.micOn ? "mic_disable" : "mic_enable")) {
                        Task { await controller.toggleMicrophone() }
                    }
                }
                if controller.filesAvailable {
                    Button(OabiText.get("send_file")) { controller.chooseFile() }
                }
                Button(OabiText.get("send_clipboard")) { Task { await controller.pushClipboard() } }
                Button(OabiText.get(controller.muted ? "unmute_remote" : "mute_remote")) { controller.toggleMute() }
                if controller.micAvailable {
                    Button(OabiText.get(controller.otherMicMuted ? "unmute_other_mic" : "mute_other_mic")) {
                        controller.toggleOtherMicrophone()
                    }
                }
                Button(OabiText.get("send_sas")) { Task { await controller.sendCtrlAltDelete() } }
                Button(OabiText.mac("Send F12", "ส่ง F12")) {
                    Task {
                        await controller.sendRemoteKey(vkCode: 0x7B, scanCode: 0x58, pressed: true)
                        await controller.sendRemoteKey(vkCode: 0x7B, scanCode: 0x58, pressed: false)
                    }
                }
                Button(OabiText.mac("Copy Last Text", "คัดลอกข้อความล่าสุด")) { controller.copyLatestTextToClipboard() }
                    .disabled(controller.snapshot.latestAnnouncement == nil)
            }
            if let transfer = controller.fileStatus {
                if let progress = transfer.progress {
                    ProgressView(value: Double(progress), total: 100) { Text(transfer.label) }
                } else {
                    Text(transfer.label)
                }
                if transfer.phase != .prompt {
                    Button(OabiText.get("file_cancel")) { controller.requestStopFile() }
                }
            }
            Button(OabiText.get("disconnect"), role: .destructive) { Task { await controller.disconnect() } }
        }
    }

    private var settings: some View {
        Section {
            // The NVDA key is always Caps Lock, as in VO NVDA Remote (Mac keyboards have no Insert).
            Picker(OabiText.mac("Capture Scope", "ขอบเขตการจับคีย์"), selection: Binding(
                get: { controller.snapshot.keyCaptureScope }, set: { controller.setKeyCaptureScope($0) }
            )) {
                Text(OabiText.mac("App Only", "เฉพาะแอป")).tag(KeyCaptureScope.application)
                Text(OabiText.mac("Whole Session", "ทั้งระบบ")).tag(KeyCaptureScope.session)
            }
            Picker(OabiText.mac("Control Toggle Hotkey", "ปุ่มลัดสลับการควบคุม"), selection: Binding(
                get: { controller.snapshot.globalToggleHotKey }, set: { controller.setGlobalToggleHotKey($0) }
            )) {
                ForEach(GlobalToggleHotKeyOption.allCases, id: \.self) { option in
                    Text(option.displayName).tag(option)
                }
            }
            Picker(OabiText.mac("Speech Output", "เสียงพูด"), selection: Binding(
                get: { controller.snapshot.speechOutputMode }, set: { controller.setSpeechOutputMode($0) }
            )) {
                ForEach(SpeechOutputMode.allCases, id: \.self) { mode in Text(mode.displayName).tag(mode) }
            }
            if controller.snapshot.keyCaptureScope == .session && !controller.snapshot.accessibilityTrusted {
                Text(OabiText.get("mac_accessibility_needed"))
                Button(OabiText.mac("Open Settings", "เปิดการตั้งค่า")) { controller.openAccessibilitySettings() }
                Button(OabiText.mac("Refresh Access", "ตรวจสอบสิทธิ์อีกครั้ง")) { controller.refreshAccessibilityPermission() }
            }
        } header: {
            Text(OabiText.mac("Settings", "การตั้งค่า"))
        }
        .disabled(controlling)
    }

    private var tools: some View {
        Section {
            Button(OabiText.mac("Custom Keymap…", "กำหนดการแมปปุ่ม…")) { showingKeymap = true }
            Button(OabiText.mac("Event Flow", "บันทึกเหตุการณ์")) { showingEventLog = true }
            Button(OabiText.mac("Calibration", "ทดสอบการจับคีย์")) { showingCalibration = true }
        }
        .disabled(controlling)
    }

    private var controlling: Bool { controller.snapshot.phase == .controlling }

    private var status: String {
        switch controller.snapshot.phase {
        case .idle: OabiText.get("disconnected")
        case .connecting: OabiText.get("connecting")
        case .reconnecting: OabiText.get("reconnecting")
        case .connected: OabiText.get(controller.hasComputer ? "connected" : "waiting_computer")
        case .controlling: OabiText.get("controlling")
        }
    }

    private func alert(_ dialog: OabiDialog) -> Alert {
        switch dialog {
        case let .message(_, title, text):
            Alert(title: Text(title), message: Text(text), dismissButton: .default(Text(OabiText.mac("OK", "ตกลง"))))
        case let .receive(file):
            Alert(title: Text(OabiText.get("file_receive_title")),
                  message: Text(OabiText.get("file_receive_question", file.name,
                                            ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))),
                  primaryButton: .default(Text(OabiText.get("yes"))) { controller.answerFile(id: file.id, accepted: true) },
                  secondaryButton: .cancel(Text(OabiText.get("no"))) { controller.answerFile(id: file.id, accepted: false) })
        case let .stop(file):
            Alert(title: Text(OabiText.get("file_cancel")),
                  message: Text(OabiText.mac("Stop this file transfer?", "หยุดการถ่ายโอนไฟล์นี้หรือไม่")),
                  primaryButton: .destructive(Text(OabiText.get("yes"))) { controller.stopFile(id: file.id) },
                  secondaryButton: .cancel(Text(OabiText.get("no"))))
        }
    }
}

/// Shown only from Help > About Oabi Remote, in its own window.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.3"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Oabi Remote").font(.title).accessibilityAddTraits(.isHeader)
            Text(OabiText.mac("Version", "เวอร์ชัน") + " " + version)
            Text(OabiText.mac(
                "Oabi Remote for Mac is a port of VO NVDA Remote by Itsawat Banlawanich (Peetchy), github.com/Peetchy/VoiceOverNVDARemote. Thank you for the original app and for permission to build on it.",
                "Oabi Remote สำหรับ Mac พอร์ตมาจาก VO NVDA Remote โดย Itsawat Banlawanich (Peetchy), github.com/Peetchy/VoiceOverNVDARemote ขอขอบคุณสำหรับแอปต้นฉบับและการอนุญาตให้นำมาต่อยอด"
            ))
            Link(OabiText.mac("VO NVDA Remote source", "ซอร์สโค้ด VO NVDA Remote"),
                 destination: URL(string: "https://github.com/Peetchy/VoiceOverNVDARemote")!)
            Button(OabiText.mac("Close", "ปิด"), action: { dismiss() }).keyboardShortcut(.defaultAction)
        }
        .padding(24)
        .frame(width: 500)
    }
}

@MainActor
private struct EventLogView: View {
    @ObservedObject var controller: RemoteSessionController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading) {
            Text(OabiText.mac("Event Flow", "บันทึกเหตุการณ์")).font(.headline)
            if controller.snapshot.eventLog.isEmpty {
                Text(OabiText.mac("No events yet", "ยังไม่มีเหตุการณ์"))
            } else {
                List(controller.snapshot.eventLog) { record in
                    Text(record.message)
                }
            }
            Button(OabiText.mac("Close", "ปิด"), action: { dismiss() }).keyboardShortcut(.defaultAction)
        }
        .padding()
        .frame(minWidth: 450, minHeight: 300)
    }
}

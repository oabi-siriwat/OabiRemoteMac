import MacRemoteCore
import SwiftUI

@main
@MainActor
struct OabiRemoteApp: App {
    // Built in a helper: Swift 6.1 crashes in SILGen when the StateObject
    // autoclosure itself contains the nested sound player construction.
    @StateObject private var controller = makeRemoteSessionController()
    @StateObject private var sparkleController = SparkleController()

    var body: some Scene {
        WindowGroup("Oabi Remote") {
            ContentView(controller: controller)
                .frame(minWidth: 520, idealWidth: 600, minHeight: 560, idealHeight: 720)
        }
        .commands {
            // The system About item is replaced: About lives only in the Help menu (one place, one text).
            CommandGroup(replacing: .appInfo) {
                Button(OabiText.mac("Check for Updates…", "ตรวจสอบการอัปเดต…")) {
                    sparkleController.checkForUpdates()
                }
                .disabled(!sparkleController.isConfigured)
            }
            CommandMenu(OabiText.mac("Remote", "รีโมต")) {
                RemoteMenu(controller: controller)
            }
            CommandGroup(replacing: .help) {
                AboutMenuItem()
            }
        }
        Window(OabiText.mac("About Oabi Remote", "เกี่ยวกับ Oabi Remote"), id: aboutWindowID) {
            AboutView()
        }
        .windowResizability(.contentSize)
    }
}

let aboutWindowID = "about"

private struct AboutMenuItem: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(OabiText.mac("About Oabi Remote", "เกี่ยวกับ Oabi Remote")) { openWindow(id: aboutWindowID) }
    }
}

/// The seven Oabi Remote commands in the menu bar (VO+M). No keyboard shortcuts on purpose:
/// chords with Home/End/Page Down need fn on Mac keyboards, and Caps Lock is VoiceOver's key.
private struct RemoteMenu: View {
    @ObservedObject var controller: RemoteSessionController

    var body: some View {
        let connected = controller.snapshot.phase == .connected || controller.snapshot.phase == .controlling
        let controlling = controller.snapshot.phase == .controlling
        Button(OabiText.get(controlling ? "control_stop" : "control_start")) { controller.run(.control) }
            .disabled(!controller.hasComputer)
        Button(OabiText.get(controller.micOn ? "mic_disable" : "mic_enable")) { controller.run(.mic) }
            .disabled(!controller.micAvailable)
        Button(OabiText.get("send_file")) { controller.run(.file) }
            .disabled(!controller.filesAvailable)
        Button(OabiText.get("send_clipboard")) { controller.run(.clipboard) }
            .disabled(!controller.hasComputer)
        Button(OabiText.get(controller.muted ? "unmute_remote" : "mute_remote")) { controller.run(.mute) }
            .disabled(!controller.hasComputer)
        Button(OabiText.get(controller.otherMicMuted ? "unmute_other_mic" : "mute_other_mic")) { controller.run(.otherMic) }
            .disabled(!controller.micAvailable)
        Button(OabiText.get("send_sas")) { controller.run(.sas) }
            .disabled(!controller.hasComputer)
        Divider()
        Button(OabiText.get("disconnect")) { controller.run(.disconnect) }
            .disabled(!connected)
    }
}

/// Lets `swift run` find the NVDA waves, which are only copied into packaged app bundles.
private let developmentSoundDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Sounds", isDirectory: true)

@MainActor
private func makeRemoteSessionController() -> RemoteSessionController {
    var soundDirectories = SystemRemoteSoundPlayer.bundledSoundDirectories
    soundDirectories.append(developmentSoundDirectory)
    let soundPlayer = SystemRemoteSoundPlayer(soundDirectories: soundDirectories)
    return RemoteSessionController(transport: NVDAProtocolTransport(), soundPlayer: soundPlayer)
}

import Foundation
import MacRemoteCore

@main
struct RelayProbe {
    @MainActor
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let key = arguments.first,
              let privacy = OabiPrivacy(rawValue: arguments.dropFirst().first ?? "control") else {
            print("usage: RelayProbe <key> [control|normal|mic|files|legacy]")
            exit(2)
        }

        let controller = RemoteSessionController(transport: NVDAProtocolTransport())
        await controller.connect(key: key, privacy: privacy)
        try? await Task.sleep(nanoseconds: 2_000_000_000)

        print("phase=\(controller.snapshot.phase)")
        print("peers=\(controller.snapshot.peers.count)")
        for event in controller.snapshot.eventLog.reversed() {
            print(event.message)
        }

        await controller.disconnect()
    }
}

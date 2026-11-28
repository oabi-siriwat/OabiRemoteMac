import Combine
import Foundation
import Sparkle

@MainActor
final class SparkleController: ObservableObject {
    let updaterController: SPUStandardUpdaterController

    let isConfigured: Bool

    init() {
        let bundle = Bundle.main
        let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let isConfigured = !feed.isEmpty && !key.isEmpty
        self.isConfigured = isConfigured
        updaterController = SPUStandardUpdaterController(startingUpdater: isConfigured, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func checkForUpdates() {
        updaterController.checkForUpdates(nil)
    }
}

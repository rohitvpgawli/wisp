import Foundation
import Sparkle

/// App updates through Sparkle 2. Only a build that carries an update key starts the updater (`build-app.sh` adds
/// `SUPublicEDKey` and `SUFeedURL` when `Resources/SparklePublicKey` exists), so local and debug builds never check.
/// Release builds check once a day and install a new version quietly the next time Wisp quits. Settings can turn that off.
/// Every update is verified twice before it's installed: Apple's Developer ID signature and our EdDSA signature.
@MainActor final class Updates: ObservableObject {
    static let shared = Updates()
    private var controller: SPUStandardUpdaterController?

    var isAvailable: Bool { controller != nil }

    func start() {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let key = info["SUPublicEDKey"] as? String, !key.isEmpty, info["SUFeedURL"] is String else {
            Log.app.notice("Updates off: this build has no update key")
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        automatic = controller.updater.automaticallyChecksForUpdates && controller.updater.automaticallyDownloadsUpdates
    }

    func checkNow() { controller?.checkForUpdates(nil) }

    /// One switch for both: look for updates daily, and download and install them without asking.
    @Published var automatic = false {
        didSet {
            guard let updater = controller?.updater, oldValue != automatic else { return }
            updater.automaticallyChecksForUpdates = automatic
            updater.automaticallyDownloadsUpdates = automatic
        }
    }
}

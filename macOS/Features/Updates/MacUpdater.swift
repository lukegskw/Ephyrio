#if EPHYRIO_DIRECT_DISTRIBUTION
import Foundation
import Observation
import Sparkle

@MainActor
@Observable
final class MacUpdater {
    static let shared = MacUpdater()

    private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var autoCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var autoDownloadObservation: NSKeyValueObservation?

    private(set) var canCheckForUpdates = false
    private(set) var automaticallyChecksForUpdates = true
    private(set) var automaticallyDownloadsUpdates = false

    private static var isAutomatedRun: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return true
        }
        return ProcessInfo.processInfo.arguments.contains { arg in
            arg.hasPrefix("--ui-testing") || arg == "--store-capture"
        }
    }

    private init() {
        let controller = SPUStandardUpdaterController(
            startingUpdater: !Self.isAutomatedRun,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        let updater = controller.updater
        canCheckForUpdates = updater.canCheckForUpdates
        automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
        automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates

        canCheckObservation = updater.observe(\.canCheckForUpdates, options: [.new]) { @Sendable [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            Task { @MainActor [weak self] in
                self?.canCheckForUpdates = value
            }
        }
        autoCheckObservation = updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { @Sendable [weak self] updater, _ in
            let value = updater.automaticallyChecksForUpdates
            Task { @MainActor [weak self] in
                self?.automaticallyChecksForUpdates = value
            }
        }
        autoDownloadObservation = updater.observe(\.automaticallyDownloadsUpdates, options: [.new]) { @Sendable [weak self] updater, _ in
            let value = updater.automaticallyDownloadsUpdates
            Task { @MainActor [weak self] in
                self?.automaticallyDownloadsUpdates = value
            }
        }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
        automaticallyChecksForUpdates = enabled
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        controller.updater.automaticallyDownloadsUpdates = enabled
        automaticallyDownloadsUpdates = enabled
    }
}
#endif

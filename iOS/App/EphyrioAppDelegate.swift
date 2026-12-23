import CarPlay
import UIKit
import Intents

/// Registers CarPlay while letting SwiftUI install its own delegate for the phone.
@MainActor
final class EphyrioAppDelegate: NSObject, UIApplicationDelegate {
    private lazy var siri = SiriMediaIntentHandler.live()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if !ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--ui-testing") }) {
            AppEnvironment.shared.chromecast.startDiscovery()
            AppEnvironment.shared.watchBridge.start()
            AppEnvironment.shared.widgetBridge.start()
        }
        return true
    }

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? {
        intent is INPlayMediaIntent ? siri : nil
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        Self.configuration(for: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        AppEnvironment.shared.downloads.handleBackgroundEvents(identifier: identifier, completion: completionHandler)
        Task { await AppEnvironment.shared.prepareDownloads() }
    }

    static func configuration(for role: UISceneSession.Role) -> UISceneConfiguration {
        // Do not return connectingSceneSession.configuration: it can already contain SwiftUI's AppSceneDelegate.
        // SwiftUI would wrap that delegate again, recursively forwarding scene callbacks to itself.
        guard role == .carTemplateApplication else {
            return UISceneConfiguration(name: nil, sessionRole: role)
        }
        let configuration = UISceneConfiguration(name: "CarPlay", sessionRole: role)
        configuration.sceneClass = CPTemplateApplicationScene.self
        configuration.delegateClass = CarPlaySceneDelegate.self
        return configuration
    }
}

import CarPlay
import UIKit

/// Registers CarPlay while letting SwiftUI install its own delegate for the phone.
@MainActor
final class JellyBeatAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        Self.configuration(for: connectingSceneSession.role)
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

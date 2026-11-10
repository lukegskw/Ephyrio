import SwiftUI

@main
struct JellyBeatApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-shell") {
                ShellPreview(queued: !ProcessInfo.processInfo.arguments.contains("--empty-queue"))
            } else {
                RootView(auth: AppEnvironment.shared.auth)
            }
            #else
            RootView(auth: AppEnvironment.shared.auth)
            #endif
        }
    }
}

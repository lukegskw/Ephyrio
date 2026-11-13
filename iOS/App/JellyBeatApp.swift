import SwiftUI

@main
struct JellyBeatApp: App {
    @UIApplicationDelegateAdaptor(JellyBeatAppDelegate.self) private var appDelegate

    init() {
        #if DEBUG
        StartupTrace.log("App init (first line of our code)")
        #endif
    }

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

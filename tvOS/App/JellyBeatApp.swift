import SwiftUI

@main
struct JellyBeatApp: App {
    init() {
        #if DEBUG
        StartupTrace.log("App init (first line of our code)")
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-tv") {
                TVPreviewView()
            } else {
                RootView(auth: AppEnvironment.shared.auth)
            }
            #else
            RootView(auth: AppEnvironment.shared.auth)
            #endif
        }
    }
}

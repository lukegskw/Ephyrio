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
            RootView(auth: AppEnvironment.shared.auth)
        }
    }
}

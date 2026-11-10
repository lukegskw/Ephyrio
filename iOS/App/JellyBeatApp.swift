import SwiftUI

@main
struct JellyBeatApp: App {
    var body: some Scene {
        WindowGroup {
            RootView(auth: AppEnvironment.shared.auth)
        }
    }
}

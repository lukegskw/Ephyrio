import SwiftUI

@main
struct JellyBeatApp: App {
    var body: some Scene {
        WindowGroup {
            HelloView()
                .frame(minWidth: 480, minHeight: 320)
                .launchAnimation()
        }
    }
}

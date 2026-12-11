import SwiftUI

/// Entry point for the companion Apple Watch remote app.
@main
struct EphyrioWatchApp: App {
    @State private var client = WatchSessionClient()

    var body: some Scene {
        WindowGroup {
            WatchRootView(client: client)
                .task {
                    client.activate()
                }
        }
    }
}

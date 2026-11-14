import SwiftUI

@main
struct JellyBeatApp: App {
    init() {
        #if DEBUG
        StartupTrace.log("App init (first line of our code)")
        #endif
    }

    var body: some Scene {
        WindowGroup("JellyBeat", id: "main") {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-mac") {
                MacShellPreview()
            } else if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                Color.clear
            } else { MacRootView() }
            #else
            MacRootView()
            #endif
        }
        .defaultSize(width: initialWindowSize.width, height: initialWindowSize.height)
        .windowResizability(.contentMinSize)
        .restorationBehavior(.automatic)
        .commands { SidebarCommands(); MacMusicCommands() }
        Settings { MacSettingsRoot().jellyBeatTheme() }
    }

    private var initialWindowSize: CGSize {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-mac"),
           ProcessInfo.processInfo.arguments.contains("--minimum-window") {
            return CGSize(width: 900, height: 600)
        }
        #endif
        return CGSize(width: 1100, height: 720)
    }
}

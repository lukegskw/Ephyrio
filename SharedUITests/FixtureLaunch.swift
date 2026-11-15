import XCTest

extension XCUIApplication {
    /// Native UIKit/AppKit labels (Clear text, Reorder, etc.) follow the launch language, not SwiftUI's locale.
    /// Keep existing English fixtures deterministic now that the app supports the simulator's other languages.
    @MainActor func launchEnglishFixture() {
        if !launchArguments.contains("-AppleLanguages") {
            launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        }
        launch()
    }
}

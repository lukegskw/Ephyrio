import CarPlay

/// The system owns the CarPlay window. Present only CarPlay templates, never the phone's SwiftUI launch overlay.
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
    private(set) var interfaceController: CPInterfaceController?
    private var home: CarPlayHomeController?
    private var library: CarPlayLibraryController?
    private var playlists: CarPlayLibraryController?
    private var nowPlaying: CarPlayNowPlayingController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        home?.stop()
        library?.stop()
        playlists?.stop()
        nowPlaying?.stop()
        self.interfaceController = interfaceController
        // CarPlay requires a root template before this callback returns. The system manages each tab's navigation.
        let root = CarPlayTemplates.root()
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
        let screen = CarPlayNowPlayingController.live(interfaceController: interfaceController)
        nowPlaying = screen
        screen.start()
        // Music started from the car shows Now Playing.
        let showNowPlaying: @MainActor () -> Void = { [weak screen] in screen?.present() }
        if let template = CarPlayTemplates.home(in: root) {
            home = CarPlayHomeController.live(template: template, interfaceController: interfaceController, nowPlaying: showNowPlaying)
            home?.start()
        }
        if let template = CarPlayTemplates.library(in: root) {
            library = CarPlayLibraryController.live(template: template, interfaceController: interfaceController, nowPlaying: showNowPlaying)
            library?.start()
        }
        if let template = CarPlayTemplates.tab(.playlists, in: root) {
            playlists = CarPlayLibraryController.live(template: template, rootList: .playlists,
                                                     interfaceController: interfaceController, nowPlaying: showNowPlaying)
            playlists?.start()
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        guard self.interfaceController === interfaceController else { return }
        home?.stop()
        home = nil
        library?.stop()
        playlists?.stop()
        library = nil
        playlists = nil
        nowPlaying?.stop()
        nowPlaying = nil
        self.interfaceController = nil
        // Disconnecting the display must not stop audio or empty the shared player's queue on the phone.
    }
}

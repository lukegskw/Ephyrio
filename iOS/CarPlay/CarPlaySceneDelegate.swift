import CarPlay
import Observation

/// The system owns the CarPlay window. Present only CarPlay templates, never the phone's SwiftUI launch overlay.
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate, CPSessionConfigurationDelegate, CPTabBarTemplateDelegate {
    private(set) var interfaceController: CPInterfaceController?
    private weak var tabBar: CPTabBarTemplate?
    private var sessionConfiguration: CPSessionConfiguration?
    private var home: CarPlayHomeController?
    private var library: CarPlayLibraryController?
    private var playlists: CarPlayLibraryController?
    private var search: CarPlaySearchController?
    private var nowPlaying: CarPlayNowPlayingController?
    private var languageGeneration = 0

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        languageGeneration += 1
        installTemplates(on: interfaceController)
        observeLanguage(generation: languageGeneration)
    }

    private func installTemplates(on interfaceController: CPInterfaceController) {
        let selectedTab = tabBar?.selectedTemplate?.userInfo as? String
        sessionConfiguration?.delegate = nil
        tabBar?.delegate = nil
        home?.stop()
        library?.stop()
        playlists?.stop()
        search?.stop()
        nowPlaying?.stop()
        self.interfaceController = interfaceController
        // CarPlay requires a root template before this callback returns. The system manages each tab's navigation.
        let root = CarPlayTemplates.root()
        tabBar = root as? CPTabBarTemplate
        if let selectedTab, let selected = tabBar?.templates.first(where: { ($0.userInfo as? String) == selectedTab }) {
            tabBar?.select(selected)
        }
        tabBar?.delegate = self
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
        let configuration = CPSessionConfiguration(delegate: self)
        sessionConfiguration = configuration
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
            library?.updateVehicleLimits(configuration.limitedUserInterfaces)
        }
        if let template = CarPlayTemplates.tab(.playlists, in: root) {
            playlists = CarPlayLibraryController.live(template: template, rootList: .playlists,
                                                     interfaceController: interfaceController, nowPlaying: showNowPlaying)
            playlists?.start()
            playlists?.updateVehicleLimits(configuration.limitedUserInterfaces)
        }
        if let template = CarPlayTemplates.tab(.search, in: root) {
            search = CarPlaySearchController.live(template: template, interfaceController: interfaceController, nowPlaying: showNowPlaying)
            search?.start()
            search?.updateVehicleLimits(configuration.limitedUserInterfaces)
        }
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        guard self.interfaceController === interfaceController else { return }
        sessionConfiguration?.delegate = nil
        sessionConfiguration = nil
        tabBar?.delegate = nil
        tabBar = nil
        home?.stop()
        home = nil
        library?.stop()
        playlists?.stop()
        search?.stop()
        library = nil
        playlists = nil
        search = nil
        nowPlaying?.stop()
        nowPlaying = nil
        self.interfaceController = nil
        languageGeneration += 1
        // Disconnecting the display must not stop audio or empty the shared player's queue on the phone.
    }

    private func observeLanguage(generation: Int) {
        _ = withObservationTracking {
            AppLanguageSettings.shared.resolvedLanguage
        } onChange: { @Sendable [weak self] in
            Task { @MainActor in
                guard let self, self.languageGeneration == generation, let controller = self.interfaceController else { return }
                self.installTemplates(on: controller)
                self.observeLanguage(generation: generation)
            }
        }
    }

    func sessionConfiguration(_ sessionConfiguration: CPSessionConfiguration,
                              limitedUserInterfacesChanged limitedUserInterfaces: CPLimitableUserInterface) {
        guard self.sessionConfiguration === sessionConfiguration else { return }
        library?.updateVehicleLimits(limitedUserInterfaces)
        playlists?.updateVehicleLimits(limitedUserInterfaces)
        search?.updateVehicleLimits(limitedUserInterfaces)
    }
    func tabBarTemplate(_ tabBarTemplate: CPTabBarTemplate, didSelect selectedTemplate: CPTemplate) {
        guard tabBar === tabBarTemplate, (selectedTemplate.userInfo as? String) == "search" else { return }
        search?.activate()
    }

}

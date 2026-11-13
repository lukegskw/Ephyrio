import CarPlay

/// The system owns the CarPlay window. Present only CarPlay templates, never the phone's SwiftUI launch overlay.
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
    private(set) var interfaceController: CPInterfaceController?
    private var home: CarPlayHomeController?
    private var library: CarPlayLibraryController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        home?.stop()
        library?.stop()
        self.interfaceController = interfaceController
        // CarPlay requires a root template before this callback returns. The system manages each tab's navigation.
        let root = CarPlayTemplates.root()
        interfaceController.setRootTemplate(root, animated: false, completion: nil)
        if let template = CarPlayTemplates.home(in: root) {
            home = CarPlayHomeController.live(template: template, interfaceController: interfaceController)
            home?.start()
        }
        if let template = CarPlayTemplates.library(in: root) {
            library = CarPlayLibraryController.live(template: template, interfaceController: interfaceController)
            library?.start()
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
        library = nil
        self.interfaceController = nil
        // Disconnecting the display must not stop audio or empty the shared player's queue on the phone.
    }
}

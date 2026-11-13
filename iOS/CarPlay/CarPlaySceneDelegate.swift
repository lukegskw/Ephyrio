import CarPlay

/// The system owns the CarPlay window. Present only CarPlay templates, never the phone's SwiftUI launch overlay.
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
    private(set) var interfaceController: CPInterfaceController?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        // CarPlay requires a root template before this callback returns. The browsable tabs follow in P4.2.
        interfaceController.setRootTemplate(Self.makeRootTemplate(), animated: false, completion: nil)
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        guard self.interfaceController === interfaceController else { return }
        self.interfaceController = nil
        // Disconnecting the display must not stop audio or empty the shared player's queue on the phone.
    }

    static func makeRootTemplate() -> CPListTemplate {
        let template = CPListTemplate(title: "JellyBeat", sections: [])
        template.emptyViewTitleVariants = ["JellyBeat"]
        return template
    }
}

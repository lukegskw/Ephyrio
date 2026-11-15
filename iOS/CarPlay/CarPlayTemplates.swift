import CarPlay
import JellyCore
import UIKit

/// Native CarPlay templates only. Each tab is a separate root, so CarPlay keeps its navigation stack when switching.
@MainActor
enum CarPlayTemplates {
    /// Keep Siri first on every audio list that exposes it, independent of content and vehicle restrictions.
    static func configureAssistant(on template: CPListTemplate, signedIn: Bool) {
        template.assistantCellConfiguration = signedIn
            ? CPAssistantCellConfiguration(position: .top, visibility: .always, assistantAction: .playMedia)
            : nil
    }

    static func home(in root: CPTemplate) -> CPListTemplate? {
        if let bar = root as? CPTabBarTemplate { return bar.templates.first as? CPListTemplate }
        return root as? CPListTemplate
    }

    /// The root of one tab, whichever position the system's tab limit left it in.
    static func tab(_ tab: CarPlayTab, in root: CPTemplate) -> CPListTemplate? {
        guard let bar = root as? CPTabBarTemplate else { return nil }
        return bar.templates.first { ($0.userInfo as? String) == tab.rawValue } as? CPListTemplate
    }

    static func library(in root: CPTemplate) -> CPListTemplate? { tab(.library, in: root) }

    static func root(maximumTabCount: Int = CPTabBarTemplate.maximumTabCount) -> CPTemplate {
        let tabs = CarPlayTab.available(maximumCount: min(maximumTabCount, CPTabBarTemplate.maximumTabCount))
        // A system that offers no tabs still needs an immediate, valid root template.
        guard !tabs.isEmpty else { return list(title: "Ephyrio") }
        return CPTabBarTemplate(templates: tabs.map(template(for:)))
    }

    private static func template(for tab: CarPlayTab) -> CPListTemplate {
        let title: String
        let symbol: String
        switch tab {
        case .home: (title, symbol) = (L10n.text("Home"), "house.fill")
        case .library: (title, symbol) = (L10n.text("Library"), "rectangle.stack.fill")
        case .playlists: (title, symbol) = (L10n.text("Playlists"), "music.note.list")
        case .search: (title, symbol) = (L10n.text("Search"), "magnifyingglass")
        }
        let template = list(title: title)
        template.tabTitle = title
        template.userInfo = tab.rawValue
        template.tabImage = UIImage(systemName: symbol)
        return template
    }

    private static func list(title: String) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        template.emptyViewTitleVariants = [title]
        return template
    }
}

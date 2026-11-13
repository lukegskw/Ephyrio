import CarPlay
import JellyCore
import UIKit

/// Native CarPlay templates only. Each tab is a separate root, so CarPlay keeps its navigation stack when switching.
@MainActor
enum CarPlayTemplates {
    static func home(in root: CPTemplate) -> CPListTemplate? {
        if let bar = root as? CPTabBarTemplate { return bar.templates.first as? CPListTemplate }
        return root as? CPListTemplate
    }

    static func root(maximumTabCount: Int = CPTabBarTemplate.maximumTabCount) -> CPTemplate {
        let tabs = CarPlayTab.available(maximumCount: min(maximumTabCount, CPTabBarTemplate.maximumTabCount))
        // A system that offers no tabs still needs an immediate, valid root template.
        guard !tabs.isEmpty else { return list(title: "JellyBeat") }
        return CPTabBarTemplate(templates: tabs.map(template(for:)))
    }

    private static func template(for tab: CarPlayTab) -> CPListTemplate {
        let title: String
        let symbol: String
        switch tab {
        case .home: (title, symbol) = ("Home", "house.fill")
        case .library: (title, symbol) = ("Library", "rectangle.stack.fill")
        case .playlists: (title, symbol) = ("Playlists", "music.note.list")
        case .search: (title, symbol) = ("Search", "magnifyingglass")
        }
        let template = list(title: title)
        template.tabTitle = title
        template.tabImage = UIImage(systemName: symbol)
        return template
    }

    private static func list(title: String) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        template.emptyViewTitleVariants = [title]
        return template
    }
}

import SwiftUI
import UIKit
import Testing
import JellyCore
@testable import JellyBeat

private actor CachedListTitles {
    var title = "Before sync"
    func update() { title = "After sync" }
    func page(_ content: LibraryContent, _ start: Int, _ limit: Int) -> LibraryPage {
        LibraryPage(items: [.track(Track(id: "track", title: title, artistName: "Artist"))], startIndex: start, totalCount: 1)
    }
}
@MainActor @Suite struct PhaseSixPresentationTests {
    private func luminance(_ color: Color) -> Double {
        let uiColor = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #expect(uiColor.getRed(&r, green: &g, blue: &b, alpha: &a))
        func linear(_ value: CGFloat) -> Double { let x = Double(value); return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    private func contrast(_ foreground: Color, _ background: Color) -> Double {
        let a = luminance(foreground), b = luminance(background)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    @Test func textAndStateColorsMeetNormalTextContrastOnEveryOpaqueSurface() {
        for surface in [Theme.ink, Theme.ink2, Theme.ink3] {
            for foreground in [Theme.text, Theme.muted, Theme.accent, Theme.gold] {
                #expect(contrast(foreground, surface) >= 4.5)
            }
        }
    }
    @Test func prominentAndSelectedControlsUseContrastingTextOnGreen() {
        #expect(contrast(Theme.onAccent, Theme.accent) >= 4.5)
    }
    @Test func aVisiblePhoneLibraryReplacesItsInvalidatedListAfterCacheSync() async throws {
        let titles = CachedListTitles()
        let model = LibraryModel(loadPage: { await titles.page($0, $1, $2) }, loadOffset: { _, _ in 0 })
        let content = LibraryContent(kind: .tracks)
        let view = NavigationStack { LibraryListView(model: model, content: content, player: ShellPreview.player(queued: false), play: { _ in }).jellyBeatTheme() }
        var scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let deadline = ContinuousClock.now + .seconds(5)
        while scene == nil, ContinuousClock.now < deadline { await Task.yield(); scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first }
        let window = UIWindow(windowScene: try #require(scene)); window.rootViewController = UIHostingController(rootView: view); window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; model.invalidate() }
        let old = model.list(for: content)
        #expect(await until { old.phase == .loaded })
        await titles.update(); model.reloadLists(of: .tracks)
        let replacement = model.list(for: content)
        #expect(replacement !== old)
        #expect(await until { replacement.phase == .loaded })
        #expect(replacement.item(at: 0)?.track?.title == "After sync")
    }
    private func until(_ condition: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < end { await Task.yield() }
        return condition()
    }
}

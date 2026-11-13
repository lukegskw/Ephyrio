import CarPlay
import Testing
@testable import JellyBeat

@MainActor @Suite struct CarPlayTemplateTests {
    @Test func theRootUsesTheSystemLimitAndEachTabHasItsOwnNamedRootAndIcon() throws {
        let bar = try #require(CarPlayTemplates.root() as? CPTabBarTemplate)
        let expected = Array(["Home", "Library", "Playlists", "Search"].prefix(CPTabBarTemplate.maximumTabCount))
        #expect(bar.templates.count <= CPTabBarTemplate.maximumTabCount)
        #expect(bar.templates.map(\.tabTitle) == expected.map(Optional.some))
        let lists = try bar.templates.map { try #require($0 as? CPListTemplate) }
        #expect(lists.map(\.title) == expected.map(Optional.some))
        #expect(lists.allSatisfy { $0.tabImage != nil })
        #expect(Set(lists.map(ObjectIdentifier.init)).count == expected.count, "tabs must not reuse the same root")
    }

    @Test func aLowerLimitCannotConstructTooManyTabs() throws {
        let limit = min(2, CPTabBarTemplate.maximumTabCount)
        let bar = try #require(CarPlayTemplates.root(maximumTabCount: limit) as? CPTabBarTemplate)
        #expect(bar.templates.count == limit)
        #expect(bar.templates.first?.tabTitle == "Home")
    }

    @Test func noTabCapacityStillProducesAValidListRoot() throws {
        for limit in [-1, 0] {
            let list = try #require(CarPlayTemplates.root(maximumTabCount: limit) as? CPListTemplate)
            #expect(list.title == "JellyBeat")
        }
    }
}

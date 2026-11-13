import Testing
@testable import JellyCore

@Suite struct CarPlayTabTests {
    @Test func theMainDestinationsAreOrderedWithSearchLast() {
        #expect(CarPlayTab.available(maximumCount: 4) == [.home, .library, .playlists, .search])
    }

    @Test(arguments: [
        (-1, []),
        (0, []),
        (1, [.home]),
        (2, [.home, .library]),
        (3, [.home, .library, .playlists]),
        (4, [.home, .library, .playlists, .search]),
        (5, [.home, .library, .playlists, .search]),
        (Int.max, [.home, .library, .playlists, .search]),
    ] as [(Int, [CarPlayTab])])
    func theSystemLimitNeverOverflowsAndPreservesPriority(limit: Int, expected: [CarPlayTab]) {
        #expect(CarPlayTab.available(maximumCount: limit) == expected)
    }
}

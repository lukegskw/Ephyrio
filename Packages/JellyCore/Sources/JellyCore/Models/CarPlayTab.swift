/// The car's primary destinations, in priority order. The platform supplies its current tab limit.
public enum CarPlayTab: String, CaseIterable, Sendable {
    case home
    case library
    case playlists
    case search

    public static func available(maximumCount: Int) -> [Self] {
        Array(allCases.prefix(max(0, maximumCount)))
    }
}

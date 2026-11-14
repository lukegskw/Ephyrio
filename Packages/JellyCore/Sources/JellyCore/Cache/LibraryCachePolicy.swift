import Foundation

/// Explicit pull-to-refresh bypasses cached values; ordinary navigation remains cache-first.
public enum LibraryCachePolicy {
    @TaskLocal public static var refresh = false
}

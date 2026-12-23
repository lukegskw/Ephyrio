import Foundation

@MainActor
public final class WhatsNewPolicy {
    private static let lastSeenVersionKey = "ephyrio.whatsNew.lastSeenVersion"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var lastSeenVersion: String? {
        defaults.string(forKey: Self.lastSeenVersionKey)
    }

    public func shouldPresent(currentVersion: String, releaseVersion: String) -> Bool {
        guard !currentVersion.isEmpty, currentVersion == releaseVersion else { return false }
        return lastSeenVersion != releaseVersion
    }

    public func markSeen(version: String) {
        guard !version.isEmpty else { return }
        defaults.set(version, forKey: Self.lastSeenVersionKey)
    }
}

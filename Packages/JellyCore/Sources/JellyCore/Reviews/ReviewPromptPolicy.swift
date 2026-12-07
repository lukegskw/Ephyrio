import Foundation

/// Decides when the app may ask the system (`requestReview`) for an App Store rating.
///
/// Kept free of SwiftUI/StoreKit so the eligibility rules are shared across platforms and unit-tested
/// deterministically. The thresholds avoid interrupting first-time setup or sessions with playback errors.
@MainActor
public final class ReviewPromptPolicy {
    public static let defaultMinimumTracks = 10
    public static let defaultMinimumDistinctDays = 2
    public static let defaultCooldownDays = 90

    private enum Key {
        static let trackCount = "ephyrio.review.trackCount"
        static let playDays = "ephyrio.review.playDays"
        static let lastPlaySessionID = "ephyrio.review.lastPlaySessionID"
        static let lastPromptedVersion = "ephyrio.review.lastPromptedVersion"
        static let lastPromptedDate = "ephyrio.review.lastPromptedDate"
    }

    private let defaults: UserDefaults
    private let calendar: Calendar
    private let minimumTracks: Int
    private let minimumDistinctDays: Int
    private let cooldownDays: Int

    public init(
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        minimumTracks: Int = ReviewPromptPolicy.defaultMinimumTracks,
        minimumDistinctDays: Int = ReviewPromptPolicy.defaultMinimumDistinctDays,
        cooldownDays: Int = ReviewPromptPolicy.defaultCooldownDays
    ) {
        self.defaults = defaults
        self.calendar = calendar
        self.minimumTracks = max(1, minimumTracks)
        self.minimumDistinctDays = max(1, minimumDistinctDays)
        self.cooldownDays = max(1, cooldownDays)
    }

    public var startedTrackCount: Int {
        defaults.integer(forKey: Key.trackCount)
    }

    public var distinctPlayDayCount: Int {
        storedDays.count
    }

    /// Records a started track session once per unique `playSessionID`, so pause/resume of the same track
    /// does not count as multiple plays.
    public func recordTrackPlay(playSessionID: String, now: Date = Date()) {
        guard !playSessionID.isEmpty else { return }
        if defaults.string(forKey: Key.lastPlaySessionID) == playSessionID { return }

        defaults.set(playSessionID, forKey: Key.lastPlaySessionID)
        defaults.set(startedTrackCount + 1, forKey: Key.trackCount)

        let day = dayStamp(for: now)
        var days = storedDays
        if !days.contains(day) {
            days.append(day)
            // Keep only the most recent stamps; we only ever need to know if `minimumDistinctDays` was met.
            let maxKept = max(minimumDistinctDays, 14)
            if days.count > maxKept {
                days = Array(days.suffix(maxKept))
            }
            defaults.set(days, forKey: Key.playDays)
        }
    }

    /// Returns true only after sustained, error-free listening across multiple days, at most once per version
    /// and outside the cooldown window.
    public func shouldPrompt(appVersion: String, now: Date = Date(), hasPlaybackError: Bool) -> Bool {
        guard !appVersion.isEmpty, !hasPlaybackError else { return false }
        guard startedTrackCount >= minimumTracks else { return false }
        guard distinctPlayDayCount >= minimumDistinctDays else { return false }
        if defaults.string(forKey: Key.lastPromptedVersion) == appVersion { return false }
        if let lastDate = defaults.object(forKey: Key.lastPromptedDate) as? Date {
            let cooldownSeconds = TimeInterval(cooldownDays) * 86_400
            if now.timeIntervalSince(lastDate) < cooldownSeconds { return false }
        }
        return true
    }

    /// Records that the system review sheet was requested for `appVersion`.
    public func markPrompted(appVersion: String, now: Date = Date()) {
        defaults.set(appVersion, forKey: Key.lastPromptedVersion)
        defaults.set(now, forKey: Key.lastPromptedDate)
    }

    private var storedDays: [String] {
        defaults.stringArray(forKey: Key.playDays) ?? []
    }

    private func dayStamp(for date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}

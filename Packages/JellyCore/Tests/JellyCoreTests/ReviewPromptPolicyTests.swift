import Foundation
import Testing
@testable import JellyCore

@MainActor @Suite struct ReviewPromptPolicyTests {
    private func makePolicy() -> (ReviewPromptPolicy, UserDefaults, String) {
        let suite = "ephyrio.review.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return (ReviewPromptPolicy(defaults: defaults, calendar: calendar), defaults, suite)
    }

    private func date(day: Int, hour: Int = 12) -> Date {
        Date(timeIntervalSince1970: TimeInterval(1_760_000_000) + TimeInterval(day * 86_400 + hour * 3_600))
    }

    @Test func requiresBothTrackCountAndMultipleDistinctDays() {
        let (policy, defaults, suite) = makePolicy()
        defer { defaults.removePersistentDomain(forName: suite) }

        let dayOne = date(day: 0)
        for i in 1...10 {
            policy.recordTrackPlay(playSessionID: "s\(i)", now: dayOne)
        }
        #expect(policy.startedTrackCount == 10)
        #expect(policy.distinctPlayDayCount == 1)
        #expect(!policy.shouldPrompt(appVersion: "1.0.2", now: dayOne, hasPlaybackError: false), "one day is not enough")

        let dayTwo = date(day: 1)
        policy.recordTrackPlay(playSessionID: "s11", now: dayTwo)
        #expect(policy.distinctPlayDayCount == 2)
        #expect(policy.shouldPrompt(appVersion: "1.0.2", now: dayTwo, hasPlaybackError: false))
    }

    @Test func duplicatePlaySessionIDsAreCountedOnce() {
        let (policy, defaults, suite) = makePolicy()
        defer { defaults.removePersistentDomain(forName: suite) }

        for _ in 1...15 {
            policy.recordTrackPlay(playSessionID: "same-session", now: date(day: 0))
        }
        policy.recordTrackPlay(playSessionID: "same-session", now: date(day: 1))
        #expect(policy.startedTrackCount == 1)
        #expect(!policy.shouldPrompt(appVersion: "1.0.2", now: date(day: 1), hasPlaybackError: false))
    }

    @Test func playbackErrorSuppressesPrompt() {
        let (policy, defaults, suite) = makePolicy()
        defer { defaults.removePersistentDomain(forName: suite) }

        for i in 1...9 { policy.recordTrackPlay(playSessionID: "s\(i)", now: date(day: 0)) }
        policy.recordTrackPlay(playSessionID: "s10", now: date(day: 1))
        #expect(!policy.shouldPrompt(appVersion: "1.0.2", now: date(day: 1), hasPlaybackError: true))
        #expect(policy.shouldPrompt(appVersion: "1.0.2", now: date(day: 1), hasPlaybackError: false))
    }

    @Test func promptsAtMostOncePerVersionAndRespectsCooldown() {
        let (policy, defaults, suite) = makePolicy()
        defer { defaults.removePersistentDomain(forName: suite) }

        for i in 1...9 { policy.recordTrackPlay(playSessionID: "s\(i)", now: date(day: 0)) }
        let eligibleDay = date(day: 1)
        policy.recordTrackPlay(playSessionID: "s10", now: eligibleDay)
        #expect(policy.shouldPrompt(appVersion: "1.0.2", now: eligibleDay, hasPlaybackError: false))

        policy.markPrompted(appVersion: "1.0.2", now: eligibleDay)
        #expect(!policy.shouldPrompt(appVersion: "1.0.2", now: date(day: 200), hasPlaybackError: false), "same version never prompts twice")
        #expect(!policy.shouldPrompt(appVersion: "1.0.3", now: date(day: 30), hasPlaybackError: false), "new version still waits for 90-day cooldown")
        #expect(policy.shouldPrompt(appVersion: "1.0.3", now: date(day: 92), hasPlaybackError: false), "new version after cooldown is eligible")
    }
}

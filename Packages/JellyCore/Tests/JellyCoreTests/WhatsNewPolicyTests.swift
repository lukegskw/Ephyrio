import Foundation
import Testing
@testable import JellyCore

@MainActor
@Suite("What's New policy")
struct WhatsNewPolicyTests {
    private func makeDefaults() -> UserDefaults {
        let suite = "ephyrio.tests.whatsNew.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func presentsOnceWhenCurrentMatchesReleaseVersion() {
        let policy = WhatsNewPolicy(defaults: makeDefaults())

        #expect(policy.shouldPresent(currentVersion: "1.0.4", releaseVersion: "1.0.4"))

        policy.markSeen(version: "1.0.4")

        #expect(!policy.shouldPresent(currentVersion: "1.0.4", releaseVersion: "1.0.4"))
        #expect(policy.lastSeenVersion == "1.0.4")
    }

    @Test func skipsWhenCurrentVersionDoesNotMatchReleaseNotes() {
        let policy = WhatsNewPolicy(defaults: makeDefaults())

        #expect(!policy.shouldPresent(currentVersion: "1.0.5", releaseVersion: "1.0.4"))
        #expect(!policy.shouldPresent(currentVersion: "", releaseVersion: "1.0.4"))
    }

    @Test func presentsAgainForNextReleaseVersion() {
        let policy = WhatsNewPolicy(defaults: makeDefaults())
        policy.markSeen(version: "1.0.4")

        #expect(!policy.shouldPresent(currentVersion: "1.0.4", releaseVersion: "1.0.4"))
        #expect(policy.shouldPresent(currentVersion: "1.0.5", releaseVersion: "1.0.5"))
    }

    @Test func ignoresEmptyVersionWhenMarkingSeen() {
        let policy = WhatsNewPolicy(defaults: makeDefaults())
        policy.markSeen(version: "")

        #expect(policy.lastSeenVersion == nil)
    }
}

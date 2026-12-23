import Foundation
import Testing
@testable import JellyCore

private func scratchDefaults() -> (UserDefaults, String) {
    let name = "ephyrio.tests.\(UUID().uuidString)"
    return (UserDefaults(suiteName: name)!, name)
}

@MainActor @Suite struct StreamingSettingsModelTests {
    @Test func startsWithFullQualityOnWifiAndLessOnCellular() {
        let model = StreamingSettingsModel(store: InMemoryStreamingSettings())
        #expect(model.quality(for: .wifi) == .original)
        #expect(model.quality(for: .cellular) == .kbps192)
    }

    @Test func eachNetworkKeepsItsOwnChoiceAndItIsSaved() {
        let (defaults, suite) = scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore(defaults: defaults))
        model.setQuality(.kbps96, for: .cellular)
        model.setQuality(.kbps320, for: .wifi)
        #expect(model.quality(for: .cellular) == .kbps96)
        #expect(model.quality(for: .wifi) == .kbps320)

        let reopened = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore(defaults: defaults))
        #expect(reopened.settings == StreamingSettings(wifi: .kbps320, cellular: .kbps96), "a new launch finds the same choices")
    }

    @Test func aDamagedValueFallsBackToTheDefaults() {
        let (defaults, suite) = scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("not json".utf8), forKey: "streamingSettings.v1")
        #expect(UserDefaultsStreamingSettingsStore(defaults: defaults).load() == StreamingSettings())
        defaults.set(Data(#"{"wifi":12345,"cellular":0}"#.utf8), forKey: "streamingSettings.v1")
        #expect(UserDefaultsStreamingSettingsStore(defaults: defaults).load() == StreamingSettings(), "an unknown quality is not guessed")
    }

    @Test func theChoiceReachesTheStreamAddress() {
        let session = UserSession(serverURL: URL(string: "https://s.test")!, serverID: "s", userID: "u", userName: "n", accessToken: "t")
        let model = StreamingSettingsModel(store: InMemoryStreamingSettings())
        let builder = StreamURLBuilder(session: session, deviceID: "d")
        func bitrate() -> String? {
            let url = builder.url(forTrack: "x", quality: model.quality(for: .cellular))
            return url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "MaxStreamingBitrate" }?.value
        }
        #expect(bitrate() == "192000")
        model.setQuality(.kbps96, for: .cellular)
        #expect(bitrate() == "96000", "the next stream address follows the setting")
        model.setQuality(.original, for: .cellular)
        #expect(bitrate() == nil, "original means no limit")
    }

    @Test func downloadQualityDefaultsPersistsAndDecodesLegacyPayload() {
        let (defaults, suite) = scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore(defaults: defaults))
        #expect(model.downloadQuality == .original)
        model.setDownloadQuality(.kbps256)
        #expect(model.downloadQuality == .kbps256)

        let reopened = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore(defaults: defaults))
        #expect(reopened.downloadQuality == .kbps256)
        #expect(reopened.settings == StreamingSettings(wifi: .original, cellular: .kbps192, autoplay: true, downloadQuality: .kbps256))

        defaults.set(Data(#"{"wifi":320,"cellular":96,"autoplay":false}"#.utf8), forKey: "streamingSettings.v1")
        let legacy = UserDefaultsStreamingSettingsStore(defaults: defaults).load()
        #expect(legacy.downloadQuality == .original)
        #expect(legacy == StreamingSettings(wifi: .kbps320, cellular: .kbps96, autoplay: false, downloadQuality: .original))
    }

    @Test func autoplayDefaultsToOnPersistsAndDecodesLegacyV1Payload() throws {
        let (defaults, suite) = scratchDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore(defaults: defaults))
        #expect(model.autoplay)
        model.setAutoplay(false)
        #expect(!model.autoplay)

        let reopened = StreamingSettingsModel(store: UserDefaultsStreamingSettingsStore(defaults: defaults))
        #expect(!reopened.autoplay)

        defaults.set(Data(#"{"wifi":320,"cellular":96}"#.utf8), forKey: "streamingSettings.v1")
        let legacy = UserDefaultsStreamingSettingsStore(defaults: defaults).load()
        #expect(legacy == StreamingSettings(wifi: .kbps320, cellular: .kbps96, autoplay: true))
    }
}

import Foundation
import Testing
@testable import JellyCore

private func builder(server: String = "https://music.test", token: String = "tok123") -> StreamURLBuilder {
    StreamURLBuilder(serverURL: URL(string: server)!, userID: "user-1", deviceID: "dev-1", accessToken: token)
}

private func queryItems(_ url: URL) -> [String: String] {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
}

@Suite struct StreamURLBuilderTests {
    @Test func buildsTheUniversalURLForOriginalQuality() throws {
        let url = try #require(builder().url(forTrack: "abc123"))
        #expect(url.absoluteString ==
            "https://music.test/Audio/abc123/universal?UserId=user-1&DeviceId=dev-1"
            + "&Container=mp3,aac,m4a,m4b,flac,alac,wav&TranscodingContainer=ts&TranscodingProtocol=hls"
            + "&AudioCodec=aac&ApiKey=tok123")
    }

    @Test func originalQualityHasNoBitrateLimit() throws {
        let url = try #require(builder().url(forTrack: "abc", quality: .original))
        #expect(queryItems(url)["MaxStreamingBitrate"] == nil)
    }

    @Test(arguments: [
        (StreamQuality.kbps320, "320000"), (.kbps256, "256000"), (.kbps192, "192000"),
        (.kbps128, "128000"), (.kbps96, "96000"),
    ])
    func limitedQualityAddsMaxStreamingBitrateInBitsPerSecond(quality: StreamQuality, expected: String) throws {
        let url = try #require(builder().url(forTrack: "abc", quality: quality))
        #expect(queryItems(url)["MaxStreamingBitrate"] == expected)
    }

    @Test func requestsHLSAACTranscodeAsTheFallback() throws {
        let items = queryItems(try #require(builder().url(forTrack: "abc")))
        #expect(items["TranscodingContainer"] == "ts")
        #expect(items["TranscodingProtocol"] == "hls")
        #expect(items["AudioCodec"] == "aac")
        #expect(items["UserId"] == "user-1")
        #expect(items["DeviceId"] == "dev-1")
    }

    @Test func doesNotClaimDirectPlayForOpusOrWebM() throws {
        let url = try #require(builder().url(forTrack: "abc"))
        let containers = try #require(queryItems(url)["Container"]).split(separator: ",")
        #expect(!containers.contains("opus"))
        #expect(!containers.contains("webm"))
        #expect(containers.contains("flac"))
        #expect(containers.contains("mp3"))
    }

    @Test func keepsASubPathPortAndHTTP() throws {
        let url = try #require(builder(server: "http://192.168.1.10:8096/jellyfin/").url(forTrack: "abc"))
        #expect(url.scheme == "http")
        #expect(url.port == 8096)
        #expect(url.absoluteString.hasPrefix("http://192.168.1.10:8096/jellyfin/Audio/abc/universal?"))
    }

    @Test func aSlashInATrackIdCannotAddPathSegments() throws {
        let url = try #require(builder().url(forTrack: "a/../b"))
        #expect(url.absoluteString.contains("/Audio/a%2F..%2Fb/universal?"))
    }

    @Test func emptyTrackIdGivesNoURL() {
        #expect(builder().url(forTrack: "") == nil)
    }

    @Test func tokenWithSpecialCharactersIsFullyEncoded() throws {
        let token = "a+b/c=d&e f"
        let url = try #require(builder(token: token).url(forTrack: "abc"))
        #expect(url.absoluteString.hasSuffix("&ApiKey=a%2Bb%2Fc%3Dd%26e%20f"))
        #expect(queryItems(url)["ApiKey"] == token, "decodes back to the original token")
        #expect(queryItems(url).count == 7, "an '&' in the token must not create extra parameters")
    }

    @Test func buildsFromASession() throws {
        let session = UserSession(
            serverURL: URL(string: "https://music.test")!, serverID: "s", userID: "user-9", userName: "lucas", accessToken: "t9")
        let url = try #require(StreamURLBuilder(session: session, deviceID: "dev-9").url(forTrack: "abc"))
        let items = queryItems(url)
        #expect(items["UserId"] == "user-9")
        #expect(items["DeviceId"] == "dev-9")
        #expect(items["ApiKey"] == "t9")
    }

    @Test func sendsTheTokenAsApiKeyBecauseApi_keyIsRejectedByTheUniversalEndpoint() throws {
        // Regression: a real Jellyfin 12.4.0 server answers 401 to `api_key` on /Audio/{id}/universal.
        let items = queryItems(try #require(builder(token: "t").url(forTrack: "abc")))
        #expect(items["ApiKey"] == "t")
        #expect(items["api_key"] == nil)
    }

    @Test func redactedAlsoHidesTheLegacyApiKeySpelling() throws {
        let legacy = try #require(URL(string: "https://music.test/Audio/a/universal?x=1&api_key=secret&y=2"))
        #expect(!StreamURLBuilder.redacted(legacy).contains("secret"))
        #expect(StreamURLBuilder.redacted(legacy).contains("x=1"))
    }

    @Test func redactedHidesTheTokenAndKeepsEverythingElse() throws {
        let url = try #require(builder(token: "super-secret").url(forTrack: "abc", quality: .kbps128))
        let text = StreamURLBuilder.redacted(url)
        #expect(!text.contains("super-secret"))
        #expect(text.contains("ApiKey=REDACTED"))
        #expect(text.contains("MaxStreamingBitrate=128000"))
        #expect(text.contains("/Audio/abc/universal"))
    }
}

@Suite struct StartTimeTicksTests {
    @Test func addsStartTimeTicksInHundredNanosecondUnits() throws {
        let url = try #require(URL(string: "https://music.test/Audio/a/universal?UserId=u&ApiKey=k"))
        let result = StreamURLBuilder.withStartTimeTicks(45.5, on: url)
        #expect(queryItems(result)["StartTimeTicks"] == "455000000")
    }

    @Test func replacesAnExistingStartTimeTicks() throws {
        let url = try #require(URL(string: "https://music.test/Audio/a/universal?StartTimeTicks=300000000&ApiKey=k"))
        let result = StreamURLBuilder.withStartTimeTicks(10, on: url)
        #expect(queryItems(result)["StartTimeTicks"] == "100000000")
        #expect(!result.absoluteString.contains("StartTimeTicks=300000000"))
    }

    @Test func removesStartTimeTicksWhenNotPositive() throws {
        let url = try #require(URL(string: "https://music.test/Audio/a/universal?StartTimeTicks=300000000&ApiKey=k"))
        for seconds in [0.0, -5.0] {
            let result = StreamURLBuilder.withStartTimeTicks(seconds, on: url)
            #expect(queryItems(result)["StartTimeTicks"] == nil)
        }
    }

    @Test func leavesFileURLsUntouched() {
        let file = URL(fileURLWithPath: "/tmp/ephyrio-test.mp3")
        #expect(StreamURLBuilder.withStartTimeTicks(45, on: file) == file)
    }

    @Test func preservesAnApiKeyContainingPlusAndAmpersand() throws {
        let token = "a+b/c=d&e f"
        let base = try #require(builder(token: token).url(forTrack: "abc"))
        let result = StreamURLBuilder.withStartTimeTicks(45, on: base)
        #expect(queryItems(result)["ApiKey"] == token, "the token must decode back unchanged")
        #expect(queryItems(result)["StartTimeTicks"] == "450000000")
        #expect(result.absoluteString.hasSuffix("&StartTimeTicks=450000000"))
    }

    @Test func directPlayTrackKeepsIdenticalURLWhetherEQIsOnOrOff() throws {
        let flac = Track(id: "t1", title: "Song", artistName: "Artist", container: "flac")
        let off = try #require(builder().url(for: flac, quality: .original, preferProgressiveTranscode: false))
        let on = try #require(builder().url(for: flac, quality: .original, preferProgressiveTranscode: true))
        #expect(off == on)
        #expect(!StreamURLBuilder.isProgressiveTranscodeURL(on))
    }

    @Test func transcodedTrackUsesStreamMP3StaticFalseWhenEQIsEnabled() throws {
        let flac = Track(id: "t1", title: "Song", artistName: "Artist", container: "flac")
        let url = try #require(builder().url(for: flac, quality: .kbps192, preferProgressiveTranscode: true))
        #expect(url.path.hasSuffix("/Audio/t1/stream.mp3"))
        #expect(queryItems(url)["Static"] == "false")
        #expect(queryItems(url)["AudioCodec"] == "mp3")
        #expect(queryItems(url)["AudioBitRate"] == "192000")
        #expect(StreamURLBuilder.isProgressiveTranscodeURL(url))

        let opus = Track(id: "t2", title: "Song", artistName: "Artist", container: "opus")
        let opusURL = try #require(builder().url(for: opus, quality: .original, preferProgressiveTranscode: true))
        #expect(opusURL.path.hasSuffix("/Audio/t2/stream.mp3"))
        #expect(queryItems(opusURL)["AudioBitRate"] == "320000")
        #expect(StreamURLBuilder.isProgressiveTranscodeURL(opusURL))

        #expect(!StreamURLBuilder.isProgressiveTranscodeURL(URL(fileURLWithPath: "/tmp/a.mp3")))
    }
}

@Suite struct StreamingSettingsTests {
    @Test func defaultsAreFullQualityOnWiFiAndDataFriendlyOnCellular() {
        let settings = StreamingSettings()
        #expect(settings.quality(for: .wifi) == .original)
        #expect(settings.quality(for: .cellular) == .kbps192)
    }

    @Test func picksTheQualityForEachNetwork() {
        let settings = StreamingSettings(wifi: .kbps320, cellular: .kbps96)
        #expect(settings.quality(for: .wifi).maxBitrate == 320_000)
        #expect(settings.quality(for: .cellular).maxBitrate == 96_000)
    }

    @Test func roundTripsThroughCodableForPersistence() throws {
        let settings = StreamingSettings(wifi: .kbps256, cellular: .kbps128)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(StreamingSettings.self, from: data) == settings)
    }

    @Test func originalHasNoBitrateAndTheRestAreOrderedByKbps() {
        #expect(StreamQuality.original.maxBitrate == nil)
        let limited = StreamQuality.allCases.compactMap(\.maxBitrate)
        #expect(limited == limited.sorted(by: >), "allCases lists qualities from best to worst")
        #expect(limited.count == StreamQuality.allCases.count - 1)
    }
}

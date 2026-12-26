import Foundation
import Testing
import JellyCore
@testable import Ephyrio

@MainActor @Suite struct StreamQualityAndEqualizerTests {
    @Test func streamQualityBadgeFormatsVerifiedLosslessAndCompactVariants() {
        let verified = StreamInfo(delivery: .directPlay, codec: "FLAC", bitrateKbps: 2_304,
                                  sampleRateHz: 96_000, bitDepth: 24, isVerified: true)
        #expect(StreamQualityBadge(info: verified).badgeText == "FLAC · 24-bit / 96 kHz")
        #expect(StreamQualityBadge(info: verified, compact: true).badgeText == "FLAC")
        let transcode = StreamInfo(delivery: .transcode, codec: "AAC", bitrateKbps: 192)
        #expect(StreamQualityBadge(info: transcode).badgeText == "AAC 192 kbps · Transcode")
        let directMP3 = StreamInfo(delivery: .directPlay, codec: "MP3", bitrateKbps: 320, sampleRateHz: 44_100, isVerified: true)
        #expect(StreamQualityBadge(info: directMP3).badgeText == "MP3")
        let offline = StreamInfo(delivery: .offline, codec: "FLAC", sampleRateHz: 44_100, bitDepth: 16)
        #expect(StreamQualityBadge(info: offline).badgeText == "FLAC · 16-bit / 44.1 kHz · Offline")
        #expect(StreamQualityBadge(info: offline, compact: true).badgeText == "FLAC · Offline")
        #expect(StreamQualityBadge(info: StreamInfo(delivery: .offline)).badgeText == "Offline")
        #expect(StreamQualityBadge(info: StreamInfo(delivery: .directPlay)).badgeText == "Direct Play")
    }

    @Test func equalizerAndCrossfadeCopyFormatCleanly() {
        #expect(EqualizerCopy.formatDB(4) == "+4 dB")
        #expect(EqualizerCopy.formatDB(-3) == "-3 dB")
        #expect(EqualizerCopy.formatDB(0) == "0 dB")
        #expect(EqualizerCopy.formatDB(0.5) == "+0.5 dB")
        #expect(EqualizerCopy.formatDB(-1.5) == "-1.5 dB")
        #expect(EqualizerCopy.compactDB(6) == "+6")
        #expect(EqualizerCopy.compactDB(0) == "0")
        #expect(EqualizerCopy.compactDB(-4) == "-4")
        #expect(CrossfadeCopy.label(for: 0) == L10n.text("Off"))
        #expect(CrossfadeCopy.label(for: 6) == L10n.text("\(6) s"))
        #expect(CrossfadeCopy.label(for: -2) == L10n.text("Off"))

        var eq = EqualizerSettings(isEnabled: false, preset: .rock)
        #expect(EqualizerCopy.summary(for: eq) == L10n.text("Off"))
        eq.isEnabled = true
        #expect(EqualizerCopy.summary(for: eq) == L10n.text("Rock"))
    }

    @Test(arguments: [AppLanguage.english, .portugueseBrazil, .spanish, .german, .french, .italian])
    func streamQualityAndEqualizerStringsAreLocalized(_ language: AppLanguage) {
        let keys = ["Equalizer", "Enable Equalizer", "Crossfade", "Bass Boost", "Direct Play", "Transcode",
                    "Sample Rate", "Verified live", "Use up and down to adjust each band. Press Select to reset a band.",
                    "New features", "Bug fixes", "Select a band to adjust its gain.",
                    "Use up and down to adjust gain. Press Select or Menu when done."]
        for key in keys {
            #expect(!L10n.key(key, language: language).isEmpty)
        }
        for feature in WhatsNewRelease.features + WhatsNewRelease.bugFixes {
            #expect(!L10n.key(feature.titleKey, language: language).isEmpty)
            #expect(!L10n.key(feature.detailKey, language: language).isEmpty)
        }
        if language != .english {
            #expect(L10n.key("Reset", language: language) != "Reset")
            #expect(L10n.key("Bass Boost", language: language) != "Bass Boost")
            #expect(L10n.key("New features", language: language) != "New features")
            #expect(L10n.key("Bug fixes", language: language) != "Bug fixes")
        }
        #expect(L10n.text("\(6) s", language: language).contains("6"))
        #expect(L10n.text("\(24)-bit", language: language).contains("24"))
        #expect(L10n.key("%lld s", language: language) == "%lld s")
        #expect(L10n.key("%@ Hz", language: language) == "%@ Hz")
    }
}

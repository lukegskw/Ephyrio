import Foundation

/// Which kind of connection the device is on. Ethernet and other unmetered links count as `.wifi`;
/// the app layer decides which one applies (tvOS and macOS are always `.wifi`).
public enum NetworkKind: Sendable, Equatable {
    case wifi
    case cellular
}

/// Maximum streaming bitrate. `original` asks for the file as stored (direct play); the others let the server
/// transcode down to at most that many kilobits per second.
public enum StreamQuality: Int, Codable, Sendable, CaseIterable, Equatable {
    case original = 0
    case kbps320 = 320
    case kbps256 = 256
    case kbps192 = 192
    case kbps128 = 128
    case kbps96 = 96

    /// Bits per second for `MaxStreamingBitrate`, or nil for no limit.
    public var maxBitrate: Int? {
        self == .original ? nil : rawValue * 1000
    }
}

/// The user's quality choice for each connection type (edited in Settings, P3.9) and playback preferences.
public enum ReplayGainMode: String, Codable, Sendable, CaseIterable, Equatable {
    case off
    case track
    case album
}

public struct StreamingSettings: Codable, Sendable, Equatable {
    public var wifi: StreamQuality
    public var cellular: StreamQuality
    public var autoplay: Bool
    /// Quality used for new downloads. Existing downloaded files keep the extension they were saved with.
    public var downloadQuality: StreamQuality
    public var replayGain: ReplayGainMode
    /// Seconds of overlap when one track hands off to the next; `0` keeps the gapless path.
    public var crossfadeSeconds: Int
    public var equalizer: EqualizerSettings

    /// Full quality on Wi-Fi, a data-friendly 192 kbps on cellular, with Autoplay enabled and downloads at original quality.
    public init(wifi: StreamQuality = .original, cellular: StreamQuality = .kbps192, autoplay: Bool = true,
                downloadQuality: StreamQuality = .original, replayGain: ReplayGainMode = .off,
                crossfadeSeconds: Int = 0, equalizer: EqualizerSettings = EqualizerSettings()) {
        self.wifi = wifi
        self.cellular = cellular
        self.autoplay = autoplay
        self.downloadQuality = downloadQuality
        self.replayGain = replayGain
        self.crossfadeSeconds = CrossfadeSettings.clamped(crossfadeSeconds)
        self.equalizer = equalizer
    }

    private enum CodingKeys: String, CodingKey {
        case wifi, cellular, autoplay, downloadQuality, replayGain, crossfadeSeconds, equalizer
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        wifi = try container.decode(StreamQuality.self, forKey: .wifi)
        cellular = try container.decode(StreamQuality.self, forKey: .cellular)
        autoplay = try container.decodeIfPresent(Bool.self, forKey: .autoplay) ?? true
        downloadQuality = try container.decodeIfPresent(StreamQuality.self, forKey: .downloadQuality) ?? .original
        replayGain = try container.decodeIfPresent(ReplayGainMode.self, forKey: .replayGain) ?? .off
        crossfadeSeconds = CrossfadeSettings.clamped(try container.decodeIfPresent(Int.self, forKey: .crossfadeSeconds) ?? 0)
        equalizer = try container.decodeIfPresent(EqualizerSettings.self, forKey: .equalizer) ?? EqualizerSettings()
    }

    public func quality(for network: NetworkKind) -> StreamQuality {
        switch network {
        case .wifi: wifi
        case .cellular: cellular
        }
    }
}

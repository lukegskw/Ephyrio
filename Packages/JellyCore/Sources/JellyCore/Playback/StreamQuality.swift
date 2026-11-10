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

/// The user's quality choice for each connection type (edited in Settings, P3.9).
public struct StreamingSettings: Codable, Sendable, Equatable {
    public var wifi: StreamQuality
    public var cellular: StreamQuality

    /// Full quality on Wi-Fi, a data-friendly 192 kbps on cellular.
    public init(wifi: StreamQuality = .original, cellular: StreamQuality = .kbps192) {
        self.wifi = wifi
        self.cellular = cellular
    }

    public func quality(for network: NetworkKind) -> StreamQuality {
        switch network {
        case .wifi: wifi
        case .cellular: cellular
        }
    }
}

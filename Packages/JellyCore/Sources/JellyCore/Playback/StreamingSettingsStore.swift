import Foundation
import Observation

/// Where the streaming choices are kept between launches.
public protocol StreamingSettingsStore: Sendable {
    func load() -> StreamingSettings
    func save(_ settings: StreamingSettings)
}

/// In `UserDefaults` as one small JSON value. A missing, damaged or newer-format value gives the defaults.
public struct UserDefaultsStreamingSettingsStore: StreamingSettingsStore {
    private let key: String
    private nonisolated(unsafe) let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard, key: String = "streamingSettings.v1") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> StreamingSettings {
        guard let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode(StreamingSettings.self, from: data) else {
            return StreamingSettings()
        }
        return value
    }

    public func save(_ settings: StreamingSettings) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: key) }
    }
}

/// In memory only (previews and tests).
public final class InMemoryStreamingSettings: StreamingSettingsStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: StreamingSettings
    public init(_ value: StreamingSettings = StreamingSettings()) { self.value = value }
    public func load() -> StreamingSettings { lock.withLock { value } }
    public func save(_ settings: StreamingSettings) { lock.withLock { value = settings } }
}

/// The live streaming choices. The player reads `settings` every time it builds a stream address and refreshes any
/// preloaded next track when quality changes; the track already playing keeps the quality it began with.
@MainActor @Observable
public final class StreamingSettingsModel {
    public private(set) var settings: StreamingSettings
    @ObservationIgnored private let store: any StreamingSettingsStore
    @ObservationIgnored public var onQualityChanged: (@MainActor (NetworkKind) -> Void)?
    @ObservationIgnored public var onReplayGainChanged: (@MainActor (ReplayGainMode) -> Void)?
    @ObservationIgnored public var onCrossfadeChanged: (@MainActor (Int) -> Void)?
    @ObservationIgnored public var onEqualizerChanged: (@MainActor (EqualizerSettings) -> Void)?

    public init(store: any StreamingSettingsStore) {
        self.store = store
        self.settings = store.load()
    }

    public var autoplay: Bool { settings.autoplay }
    public var downloadQuality: StreamQuality { settings.downloadQuality }
    public var replayGain: ReplayGainMode { settings.replayGain }
    public var crossfadeSeconds: Int { settings.crossfadeSeconds }
    public var equalizer: EqualizerSettings { settings.equalizer }

    public func setQuality(_ quality: StreamQuality, for network: NetworkKind) {
        let previous = settings.quality(for: network)
        switch network {
        case .wifi: settings.wifi = quality
        case .cellular: settings.cellular = quality
        }
        store.save(settings)
        if previous != quality {
            onQualityChanged?(network)
        }
    }

    public func setDownloadQuality(_ quality: StreamQuality) {
        settings.downloadQuality = quality
        store.save(settings)
    }

    public func setAutoplay(_ enabled: Bool) {
        settings.autoplay = enabled
        store.save(settings)
    }

    public func setReplayGain(_ mode: ReplayGainMode) {
        settings.replayGain = mode
        store.save(settings)
        onReplayGainChanged?(mode)
    }

    public func setCrossfadeSeconds(_ seconds: Int) {
        settings.crossfadeSeconds = CrossfadeSettings.clamped(seconds)
        store.save(settings)
        onCrossfadeChanged?(settings.crossfadeSeconds)
    }

    public func setEqualizer(_ equalizer: EqualizerSettings) {
        settings.equalizer = equalizer
        store.save(settings)
        onEqualizerChanged?(equalizer)
    }

    public func quality(for network: NetworkKind) -> StreamQuality { settings.quality(for: network) }
}

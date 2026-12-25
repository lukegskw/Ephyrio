import Foundation

/// A curated graphic-equalizer curve. Each case maps onto ten ISO band gains (32 Hz … 16 kHz).
public enum EqualizerPreset: String, Codable, Sendable, CaseIterable, Equatable, Identifiable {
    case flat
    case bassBoost
    case trebleBoost
    case vocal
    case electronic
    case rock
    case jazz
    case classical
    case acoustic
    case podcast
    case lateNight
    case custom

    public var id: String { rawValue }

    /// Ten band gains in dB for `[32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]` Hz.
    public var bandGainsDB: [Double] {
        switch self {
        case .flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .bassBoost: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]
        case .trebleBoost: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]
        case .vocal: [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1]
        case .electronic: [5, 4, 2, 0, -2, 0, 2, 4, 5, 4]
        case .rock: [4, 3, 2, 0, -1, 0, 2, 3, 4, 3]
        case .jazz: [3, 2, 1, 1, -1, -1, 0, 1, 2, 3]
        case .classical: [4, 3, 2, 1, 0, 0, 0, 2, 3, 4]
        case .acoustic: [3, 2, 1, 1, 2, 1, 2, 3, 2, 1]
        case .podcast: [-4, -3, -1, 1, 3, 4, 4, 2, 0, -2]
        case .lateNight: [2, 2, 1, 0, 0, 1, 1, 0, -1, -2]
        case .custom: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        }
    }
}

/// The user's 10-band equalizer state. Always kept normalized: ten finite band gains clamped to `[-12, 12]` dB.
public struct EqualizerSettings: Codable, Sendable, Equatable {
    public static let frequenciesHz: [Double] = [32, 64, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    public static let bandLabels: [String] = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]
    public static let bandCount = 10
    public static let minGainDB: Double = -12
    public static let maxGainDB: Double = 12

    public var isEnabled: Bool
    public var preset: EqualizerPreset
    public var bandGainsDB: [Double]
    public var preampDB: Double

    public init(isEnabled: Bool = false, preset: EqualizerPreset = .flat, bandGainsDB: [Double]? = nil, preampDB: Double = 0) {
        self.isEnabled = isEnabled
        self.preset = preset
        self.bandGainsDB = Self.normalizedBands(bandGainsDB ?? preset.bandGainsDB)
        self.preampDB = Self.clampedGain(preampDB)
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled, preset, bandGainsDB, preampDB
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        let preset = (try container.decodeIfPresent(EqualizerPreset.self, forKey: .preset)) ?? .flat
        let bands = try container.decodeIfPresent([Double].self, forKey: .bandGainsDB)
        let preamp = try container.decodeIfPresent(Double.self, forKey: .preampDB) ?? 0
        self.init(isEnabled: enabled, preset: preset, bandGainsDB: bands, preampDB: preamp)
    }

    /// True when the equalizer changes nothing audibly: no preamp and every band at unity gain.
    public var isEffectivelyFlat: Bool {
        abs(preampDB) < 0.01 && bandGainsDB.allSatisfy { abs($0) < 0.01 }
    }

    public mutating func applyPreset(_ preset: EqualizerPreset) {
        self.preset = preset
        if preset != .custom {
            bandGainsDB = Self.normalizedBands(preset.bandGainsDB)
        }
    }

    public mutating func setBand(_ index: Int, gainDB: Double) {
        guard bandGainsDB.indices.contains(index) else { return }
        bandGainsDB[index] = Self.clampedGain(gainDB)
        preset = .custom
    }

    public mutating func setPreamp(_ gainDB: Double) {
        preampDB = Self.clampedGain(gainDB)
    }

    /// Back to a flat curve and zero preamp, keeping the enabled state untouched.
    public mutating func reset() {
        preset = .flat
        bandGainsDB = Self.normalizedBands(EqualizerPreset.flat.bandGainsDB)
        preampDB = 0
    }

    static func clampedGain(_ db: Double) -> Double {
        guard db.isFinite else { return 0 }
        return min(max(db, minGainDB), maxGainDB)
    }

    static func normalizedBands(_ gains: [Double]) -> [Double] {
        var result = gains.map(clampedGain)
        if result.count < bandCount {
            result.append(contentsOf: repeatElement(0, count: bandCount - result.count))
        } else if result.count > bandCount {
            result = Array(result.prefix(bandCount))
        }
        return result
    }
}

/// Crossfade configuration: an integer second count plus the equal-power fade curve shared with the audio layer.
public enum CrossfadeSettings {
    public static let minSeconds = 0
    public static let maxSeconds = 12
    public static let presets: [Int] = [0, 2, 4, 6, 8, 10, 12]

    public static func clamped(_ seconds: Int) -> Int {
        min(max(seconds, minSeconds), maxSeconds)
    }

    /// Equal-power fade-in/fade-out gains. At `0` the outgoing is full and the incoming silent; at `1` the reverse.
    /// Squaring keeps the summed power roughly constant through the overlap.
    public static func equalPowerGains(progress: Double) -> (outgoing: Float, incoming: Float) {
        let t = min(max(progress, 0), 1)
        return (Float(cos(t * .pi / 2)), Float(sin(t * .pi / 2)))
    }

    /// The fade length actually worth using for a track, or `nil` when a crossfade is pointless (requested off,
    /// an unknown/infinite duration, or a track too short to overlap cleanly).
    public static func effectiveDuration(requested: TimeInterval, trackDuration: TimeInterval) -> TimeInterval? {
        guard requested > 0, trackDuration.isFinite else { return nil }
        guard trackDuration >= max(requested * 2, 8) else { return nil }
        return min(requested, trackDuration * 0.35)
    }
}

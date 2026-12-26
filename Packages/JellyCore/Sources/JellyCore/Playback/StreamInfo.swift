import CoreAudioTypes
import Foundation

/// How a track reaches the player.
public enum StreamDelivery: String, Codable, Sendable, Equatable {
    case directPlay
    case transcode
    case offline
}

/// What a live inspection of the playing `AVPlayerItem` measured.
public struct StreamMetrics: Sendable, Equatable {
    /// Normalized codec (`FLAC`, `ALAC`, `AAC`, `MP3`, `WAV`, `OPUS`, `PCM`, ...).
    public let codec: String?
    /// Kilo bits per second, when known and positive.
    public let bitrateKbps: Int?
    /// Hz (44100, 48000, 96000, ...).
    public let sampleRateHz: Int?
    /// Bits per sample (16, 24, 32, ...).
    public let bitDepth: Int?
    public let isHLS: Bool

    public init(codec: String? = nil, bitrateKbps: Int? = nil, sampleRateHz: Int? = nil,
                bitDepth: Int? = nil, isHLS: Bool = false) {
        self.codec = codec
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
        self.isHLS = isHLS
    }

    /// Normalizes a container/codec string into a canonical codec label, or nil when it is empty.
    public static func normalizedCodec(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch trimmed.lowercased() {
        case "flac": return "FLAC"
        case "alac": return "ALAC"
        case "aac", "m4a", "m4b": return "AAC"
        case "mp3": return "MP3"
        case "wav": return "WAV"
        case "aiff", "aif": return "AIFF"
        case "opus": return "OPUS"
        case "ogg": return "OGG"
        case "wma": return "WMA"
        case "pcm": return "PCM"
        default: return trimmed.uppercased()
        }
    }

    /// True only when a stream URL's **path** (never its hostname or query string) identifies an HLS playlist or
    /// segment — so hostnames such as Tailscale's `*.ts.net` and query parameters like `TranscodingProtocol=hls` are
    /// never mistaken for an active HLS transcode.
    public static func isHLSURL(_ url: URL) -> Bool {
        let path = url.path.lowercased()
        return path.hasSuffix(".m3u8") || path.hasSuffix(".ts") || path.contains("/hls/") || path.hasSuffix("/hls")
    }

    public static func isHLSURI(_ raw: String?) -> Bool {
        guard let raw, let url = URL(string: raw) else { return false }
        return isHLSURL(url)
    }

    /// A display codec for an `AudioFormatID`, or nil for a format we do not label.
    public static func codecName(for formatID: AudioFormatID) -> String? {
        switch formatID {
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2,
             kAudioFormatMPEG4AAC_LD, kAudioFormatMPEG4AAC_ELD: return "AAC"
        case kAudioFormatMPEGLayer3: return "MP3"
        case kAudioFormatLinearPCM: return "PCM"
        case kAudioFormatOpus: return "OPUS"
        default: return nil
        }
    }
}

/// What the badge should show about the playing track: how it is delivered, and — once the audio layer
/// reports its live measurements — the real codec, bitrate, sample rate and bit depth.
public struct StreamInfo: Sendable, Equatable {
    public let delivery: StreamDelivery
    public let codec: String?
    public let bitrateKbps: Int?
    public let sampleRateHz: Int?
    public let bitDepth: Int?
    /// True once live measurements have been merged in (not just the baseline estimate).
    public let isVerified: Bool

    public init(delivery: StreamDelivery, codec: String? = nil, bitrateKbps: Int? = nil,
                sampleRateHz: Int? = nil, bitDepth: Int? = nil, isVerified: Bool = false) {
        self.delivery = delivery
        self.codec = codec
        self.bitrateKbps = bitrateKbps
        self.sampleRateHz = sampleRateHz
        self.bitDepth = bitDepth
        self.isVerified = isVerified
    }

    /// True when the track is delivered without loss and its codec is a lossless one.
    public var isLossless: Bool {
        guard delivery != .transcode, let codec else { return false }
        return ["FLAC", "ALAC", "WAV", "PCM", "AIFF"].contains(codec)
    }

    /// `44100` → `"44.1 kHz"`, `48000` → `"48 kHz"`, `96000` → `"96 kHz"`. Arithmetic only, so it is
    /// identical across locales.
    public var formattedSampleRate: String? {
        guard let sampleRateHz, sampleRateHz > 0 else { return nil }
        if sampleRateHz % 1000 == 0 { return "\(sampleRateHz / 1000) kHz" }
        if sampleRateHz % 100 == 0 {
            let tenths = sampleRateHz / 100
            return "\(tenths / 10).\(tenths % 10) kHz"
        }
        return "\(sampleRateHz) Hz"
    }

    /// The technical detail line (`"24-bit / 96 kHz"`, `"192 kbps"`, ...).
    public var technicalSummary: String? {
        if let bitDepth, bitDepth > 0, let sampleRate = formattedSampleRate {
            return "\(bitDepth)-bit / \(sampleRate)"
        }
        if let sampleRate = formattedSampleRate, isLossless {
            return sampleRate
        }
        if let bitrateKbps, bitrateKbps > 0 {
            return "\(bitrateKbps) kbps"
        }
        return formattedSampleRate
    }

    /// The concise format portion shown before the delivery method. Bitrate appears on the pill only for transcodes
    /// (confirming the configured bitrate cap); Direct Play and Offline keep the pill clean and expose bitrate in the
    /// detail popover.
    public var compactFormatLabel: String {
        if delivery == .transcode {
            if let codec, let bitrateKbps, bitrateKbps > 0 { return "\(codec) \(bitrateKbps) kbps" }
            if let codec { return codec }
            if let bitrateKbps, bitrateKbps > 0 { return "\(bitrateKbps) kbps" }
            return ""
        }
        return codec ?? ""
    }

    /// Merges live measurements onto the baseline estimate, marking the result verified.
    public func merging(_ metrics: StreamMetrics) -> StreamInfo {
        let metricCodec = StreamMetrics.normalizedCodec(metrics.codec)
        // A WAV file decodes to linear PCM: keep labeling it WAV.
        let resolvedCodec: String?
        if codec == "WAV", metricCodec == "PCM" {
            resolvedCodec = "WAV"
        } else {
            resolvedCodec = metricCodec ?? codec
        }

        let resolvedDelivery: StreamDelivery
        if delivery == .offline {
            resolvedDelivery = .offline
        } else if metrics.isHLS {
            resolvedDelivery = .transcode
        } else if let resolvedCodec, ["FLAC", "ALAC", "WAV", "PCM", "AIFF"].contains(resolvedCodec) {
            resolvedDelivery = .directPlay
        } else {
            resolvedDelivery = delivery
        }

        // Once a non-HLS track's bitrate has been measured, keep it stable so incremental VBR estimates don't jitter
        // across play/pause cycles.
        let resolvedBitrateKbps: Int?
        if isVerified, !metrics.isHLS, let existing = bitrateKbps {
            resolvedBitrateKbps = existing
        } else {
            resolvedBitrateKbps = metrics.bitrateKbps ?? bitrateKbps
        }

        return StreamInfo(
            delivery: resolvedDelivery,
            codec: resolvedCodec,
            bitrateKbps: resolvedBitrateKbps,
            sampleRateHz: metrics.sampleRateHz ?? sampleRateHz,
            bitDepth: metrics.bitDepth ?? bitDepth,
            isVerified: true
        )
    }

    /// The best estimate before any live measurements: a local file, a direct play of the stored container,
    /// or a transcode at the requested bitrate.
    public static func baseline(track: Track, localURL: URL?, quality: StreamQuality,
                                transcodeCodec: String = "AAC") -> StreamInfo {
        if let localURL {
            let codec = StreamMetrics.normalizedCodec(localURL.pathExtension) ?? StreamMetrics.normalizedCodec(track.container)
            return StreamInfo(delivery: .offline, codec: codec)
        }
        if StreamURLBuilder.playMethod(for: track, quality: quality) == .directPlay {
            return StreamInfo(delivery: .directPlay, codec: StreamMetrics.normalizedCodec(track.container))
        }
        let codec = StreamMetrics.normalizedCodec(transcodeCodec) ?? "AAC"
        let bitrateKbps = quality.maxBitrate.map { $0 / 1000 }
        return StreamInfo(delivery: .transcode, codec: codec, bitrateKbps: bitrateKbps)
    }
}

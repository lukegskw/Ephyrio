import SwiftUI
import JellyCore

extension StreamDelivery {
    @MainActor var displayName: String {
        switch self {
        case .directPlay: L10n.text("Direct Play")
        case .transcode: L10n.text("Transcode")
        case .offline: L10n.text("Offline")
        }
    }
}

extension EqualizerPreset {
    @MainActor var displayName: String {
        switch self {
        case .flat: L10n.text("Flat")
        case .bassBoost: L10n.text("Bass Boost")
        case .trebleBoost: L10n.text("Treble Boost")
        case .vocal: L10n.text("Vocal")
        case .electronic: L10n.text("Electronic")
        case .rock: L10n.text("Rock")
        case .jazz: L10n.text("Jazz")
        case .classical: L10n.text("Classical")
        case .acoustic: L10n.text("Acoustic")
        case .podcast: L10n.text("Podcast")
        case .lateNight: L10n.text("Late Night")
        case .custom: L10n.text("Custom")
        }
    }
}

enum CrossfadeCopy {
    @MainActor static func label(for seconds: Int) -> String {
        seconds <= 0 ? L10n.text("Off") : L10n.text("\(seconds) s")
    }
}

enum EqualizerCopy {
    @MainActor static func summary(for settings: EqualizerSettings) -> String {
        settings.isEnabled ? settings.preset.displayName : L10n.text("Off")
    }

    static func compactDB(_ db: Double) -> String {
        let value = Int(db.rounded())
        return value > 0 ? "+\(value)" : "\(value)"
    }

    static func formatDB(_ db: Double) -> String {
        let rounded = (db * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.001 {
            let value = Int(rounded)
            return "\(value > 0 ? "+\(value)" : "\(value)") dB"
        }
        let value = String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), rounded)
        return "\(rounded > 0 ? "+\(value)" : value) dB"
    }
}

/// A live pill showing how the playing track is delivered and, once measured, its real format.
struct StreamQualityBadge: View {
    let info: StreamInfo
    var compact: Bool = false
    var interactive: Bool = true

    @State private var showsDetails = false

    @MainActor var badgeText: String {
        let format = info.compactFormatLabel
        let delivery = info.delivery.displayName
        if !compact, info.isLossless, let tech = info.technicalSummary {
            return format.isEmpty ? "\(tech) · \(delivery)" : "\(format) · \(tech) · \(delivery)"
        }
        return format.isEmpty ? delivery : "\(format) · \(delivery)"
    }

    private var iconName: String {
        switch info.delivery {
        case .offline: "arrow.down.circle.fill"
        case .transcode: "waveform.path"
        case .directPlay: info.isLossless ? "waveform" : "waveform.path"
        }
    }

    private var iconColor: Color {
        if info.isLossless { return Theme.accent }
        return info.delivery == .transcode ? Theme.gold : Theme.muted
    }

    private var textColor: Color {
        info.isLossless ? Theme.text : Theme.muted
    }

    private var borderColor: Color {
        if info.isLossless { return Theme.accent.opacity(0.38) }
        return info.delivery == .transcode ? Theme.gold.opacity(0.35) : Theme.line
    }

    private var backgroundColor: Color {
        if info.isLossless { return Theme.accent.opacity(0.12) }
        return Theme.ink3
    }

    private var badgeFont: Font {
        #if os(tvOS)
        return .callout.weight(.semibold)
        #else
        return compact ? .caption2.weight(.semibold) : .caption.weight(.semibold)
        #endif
    }

    var body: some View {
        #if os(iOS) || os(macOS)
        if interactive {
            Button { showsDetails.toggle() } label: { pill }
                .buttonStyle(.plain)
                .popover(isPresented: $showsDetails) {
                    StreamQualityDetailView(info: info)
                        .ephyrioTheme()
                        .presentationBackground(Theme.ink)
                }
                .accessibilityLabel(badgeText)
                .accessibilityIdentifier("player.streamQualityBadge")
        } else {
            accessiblePill
        }
        #else
        accessiblePill
        #endif
    }

    private var accessiblePill: some View {
        pill
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(badgeText)
            .accessibilityIdentifier("player.streamQualityBadge")
    }

    private var pill: some View {
        HStack(spacing: 5) {
            Image(systemName: iconName)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)
            Text(badgeText)
                .font(badgeFont)
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 3 : 5)
        .background(backgroundColor, in: Capsule())
        .overlay { Capsule().strokeBorder(borderColor, lineWidth: 1) }
        .contentShape(Capsule())
    }
}

private struct StreamQualityDetailView: View {
    let info: StreamInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .foregroundStyle(info.isLossless ? Theme.accent : Theme.muted)
                Text(L10n.text("Stream quality"))
                    .font(.headline)
            }
            VStack(spacing: 10) {
                row(L10n.text("Delivery"), info.delivery.displayName)
                if let codec = info.codec, !codec.isEmpty {
                    row(L10n.text("Codec"), codec)
                }
                if let bitrate = info.bitrateKbps, bitrate > 0 {
                    row(L10n.text("Bitrate"), L10n.text("\(bitrate) kbps"))
                }
                if let rate = info.formattedSampleRate {
                    row(L10n.text("Sample Rate"), rate)
                }
                if let depth = info.bitDepth, depth > 0 {
                    row(L10n.text("Bit Depth"), L10n.text("\(depth)-bit"))
                }
                row(L10n.text("Verification"),
                    info.isVerified ? L10n.text("Verified live") : L10n.text("Estimated"),
                    valueColor: info.isVerified ? Theme.accent : Theme.gold)
            }
        }
        .padding(20)
        .frame(minWidth: 260, alignment: .leading)
        .background(Theme.ink)
        .accessibilityIdentifier("player.streamQualityDetail")
    }

    private func row(_ title: String, _ value: String, valueColor: Color = Theme.text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 12)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }
}

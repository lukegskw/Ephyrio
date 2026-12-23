import SwiftUI
import JellyCore

/// A label, so the caller can wrap it in a Button or NavigationLink and attach a context menu.
struct TrackRow: View {
    let track: Track
    var isCurrent = false
    var isPlaying = false
    var showsArtwork = true
    var isDownloaded = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 12) {
            if showsArtwork {
                ArtworkView(image: track.image, cornerRadius: 8, pixelWidth: 160)
                    .frame(width: 48, height: 48)
                    .overlay(alignment: .bottomTrailing) {
                        if isCurrent {
                            Image(systemName: isPlaying ? "waveform" : "pause.fill")
                                .font(.caption2).foregroundStyle(Theme.text).padding(3)
                                .background(Theme.ink2, in: Circle()).accessibilityHidden(true)
                        }
                    }
            } else {
                Group {
                    if isCurrent {
                        Image(systemName: isPlaying ? "waveform" : "pause.fill")
                            .foregroundStyle(Theme.accent)
                    } else {
                        Text(track.trackNumber.map(String.init) ?? "–")
                            .foregroundStyle(Theme.muted)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .frame(width: 28)
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isCurrent ? Theme.accent : Theme.text)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                Text(track.artistName)
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                if dynamicTypeSize.isAccessibilitySize { durationLabel }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isDownloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            if track.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.gold)
                    .accessibilityHidden(true)
            }
            if !dynamicTypeSize.isAccessibilitySize { durationLabel }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilityStatus)
    }

    private var durationLabel: some View {
        Text(Duration.seconds(track.duration.isFinite ? max(track.duration, 0) : 0).formatted(.time(pattern: .minuteSecond)))
            .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
    }

    private var accessibilityStatus: String {
        [isCurrent ? (isPlaying ? L10n.text("Now playing") : L10n.text("Paused")) : nil, track.isFavorite ? L10n.text("Favorite") : nil,
         isDownloaded ? L10n.text("Available offline") : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

#if DEBUG
#Preview("Tracks · normal, playing, paused") {
    VStack(spacing: 0) {
        TrackRow(track: ComponentPreviewData.tracks[0])
        TrackRow(track: ComponentPreviewData.tracks[1], isCurrent: true, isPlaying: true, showsArtwork: false)
        TrackRow(track: ComponentPreviewData.tracks[2], isCurrent: true, showsArtwork: false)
    }
    .frame(width: 340)
    .padding()
    .environment(\.artworkStore, ComponentPreviewData.artwork)
    .ephyrioTheme()
}
#endif

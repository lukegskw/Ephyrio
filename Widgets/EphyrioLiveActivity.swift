import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct EphyrioLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: EphyrioNowPlayingAttributes.self) { context in
            EphyrioLiveActivityLockScreenView(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    LiveArtworkView(fileName: context.state.artworkFileName, size: 56, cornerRadius: 12)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: ToggleFavoriteIntent()) {
                        Image(systemName: context.state.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(context.state.isFavorite ? WidgetStyle.gold : WidgetStyle.text)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(context.state.isFavorite ? Text("Remove from favorites") : Text("Add to favorites"))
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title)
                            .font(.headline)
                            .foregroundStyle(WidgetStyle.text)
                            .lineLimit(1)
                        Text(context.state.artist)
                            .font(.caption)
                            .foregroundStyle(WidgetStyle.muted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        LiveProgressView(state: context.state)
                        HStack(spacing: 28) {
                            Button(intent: PreviousTrackIntent()) {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(WidgetStyle.text)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Previous track"))
                            Button(intent: TogglePlaybackIntent()) {
                                Image(systemName: context.state.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(WidgetStyle.onAccent)
                                    .frame(width: 40, height: 40)
                                    .background(WidgetStyle.accent, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(context.state.isPlaying ? Text("Pause") : Text("Play"))
                            Button(intent: NextTrackIntent()) {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(WidgetStyle.text)
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Next track"))
                        }
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                LiveArtworkView(fileName: context.state.artworkFileName, size: 24, cornerRadius: 6)
            } compactTrailing: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .foregroundStyle(WidgetStyle.accent)
            } minimal: {
                Image(systemName: context.state.isPlaying ? "waveform" : "music.note")
                    .foregroundStyle(WidgetStyle.accent)
            }
            .keylineTint(WidgetStyle.accent)
        }
    }
}

struct EphyrioLiveActivityLockScreenView: View {
    let state: EphyrioNowPlayingAttributes.ContentState

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                LiveArtworkView(fileName: state.artworkFileName, size: 56, cornerRadius: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(.headline)
                        .foregroundStyle(WidgetStyle.text)
                        .lineLimit(1)
                    Text(state.artist)
                        .font(.subheadline)
                        .foregroundStyle(WidgetStyle.muted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(intent: ToggleFavoriteIntent()) {
                    Image(systemName: state.isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(state.isFavorite ? WidgetStyle.gold : WidgetStyle.text)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.isFavorite ? Text("Remove from favorites") : Text("Add to favorites"))
            }
            LiveProgressView(state: state)
            HStack(spacing: 24) {
                Button(intent: PreviousTrackIntent()) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(WidgetStyle.text)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Previous track"))
                Button(intent: TogglePlaybackIntent()) {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(WidgetStyle.onAccent)
                        .frame(width: 42, height: 42)
                        .background(WidgetStyle.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.isPlaying ? Text("Pause") : Text("Play"))
                Button(intent: NextTrackIntent()) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(WidgetStyle.text)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Next track"))
            }
        }
        .padding(16)
        .activityBackgroundTint(WidgetStyle.ink)
        .activitySystemActionForegroundColor(WidgetStyle.accent)
    }
}

struct LiveProgressView: View {
    let state: EphyrioNowPlayingAttributes.ContentState

    var body: some View {
        Group {
            if state.isPlaying, let interval = state.playbackInterval {
                ProgressView(timerInterval: interval, countsDown: false)
                    .tint(WidgetStyle.accent)
            } else {
                ProgressView(
                    value: min(max(state.elapsed, 0), max(state.duration, 1)),
                    total: max(state.duration, 1)
                )
                .tint(WidgetStyle.accent)
                .progressViewStyle(.linear)
            }
        }
    }
}

struct LiveArtworkView: View {
    let fileName: String?
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let url = WidgetSnapshotStore.standard.artworkURL(named: fileName),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    WidgetStyle.ink3
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(WidgetStyle.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

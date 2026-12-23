import AppIntents
import SwiftUI
import UIKit
import WidgetKit

enum WidgetStyle {
    static let ink = color(0x0d100e)
    static let ink2 = color(0x141815)
    static let ink3 = color(0x1c211e)
    static let line = color(0x28302b)
    static let text = color(0xf3f5f3)
    static let muted = color(0x8f9a93)
    static let accent = color(0x2bb673)
    static let onAccent = ink
    static let gold = color(0xe9c46a)
    static let background = LinearGradient(
        colors: [ink2, ink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static func color(_ hex: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: 1
        )
    }
}

struct EphyrioNowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetNowPlayingSnapshot
}

struct EphyrioNowPlayingProvider: TimelineProvider {
    private let store: WidgetSnapshotStore

    init(store: WidgetSnapshotStore = .standard) {
        self.store = store
    }

    func placeholder(in context: Context) -> EphyrioNowPlayingEntry {
        EphyrioNowPlayingEntry(date: Date(), snapshot: .empty(isSignedIn: true))
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (EphyrioNowPlayingEntry) -> Void) {
        let snapshot = store.load()
        completion(EphyrioNowPlayingEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<EphyrioNowPlayingEntry>) -> Void) {
        let snapshot = store.load()
        let date = Date()
        let policy: TimelineReloadPolicy
        if snapshot.isPlaying, let interval = snapshot.playbackInterval {
            policy = .after(interval.upperBound)
        } else {
            policy = .never
        }
        completion(Timeline(entries: [EphyrioNowPlayingEntry(date: date, snapshot: snapshot)], policy: policy))
    }
}

struct EphyrioNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetAppGroup.widgetKind, provider: EphyrioNowPlayingProvider()) { entry in
            EphyrioNowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("Control Ephyrio from your Home and Lock Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct EphyrioNowPlayingWidgetView: View {
    let entry: EphyrioNowPlayingEntry

    @Environment(\.widgetFamily) private var family

    private var snapshot: WidgetNowPlayingSnapshot {
        entry.snapshot
    }

    var body: some View {
        content
            .containerBackground(for: .widget) {
                if family == .accessoryRectangular || family == .accessoryCircular {
                    Color.clear
                } else {
                    WidgetStyle.background
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryRectangular:
            accessoryRectangular
        case .accessoryCircular:
            accessoryCircular
        case .systemMedium:
            medium
        default:
            small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                artwork(size: 64, cornerRadius: 12)
                Spacer(minLength: 0)
                if snapshot.trackID != nil {
                    playbackButton(size: 34)
                }
            }
            Spacer(minLength: 0)
            if snapshot.trackID != nil {
                Text(snapshot.title ?? "")
                    .font(.headline)
                    .foregroundStyle(WidgetStyle.text)
                    .lineLimit(1)
                Text(snapshot.artist ?? "")
                    .font(.caption)
                    .foregroundStyle(WidgetStyle.muted)
                    .lineLimit(1)
            } else {
                Text(snapshot.isSignedIn ? "Nothing playing" : "Sign in to Ephyrio")
                    .font(.headline)
                    .foregroundStyle(WidgetStyle.text)
                    .lineLimit(2)
                Text("Ephyrio")
                    .font(.caption)
                    .foregroundStyle(WidgetStyle.muted)
            }
        }
        .padding(14)
    }

    private var medium: some View {
        HStack(spacing: 14) {
            artwork(size: 92, cornerRadius: 16)
            VStack(alignment: .leading, spacing: 4) {
                if snapshot.trackID != nil {
                    Text(snapshot.title ?? "")
                        .font(.headline)
                        .foregroundStyle(WidgetStyle.text)
                        .lineLimit(1)
                    Text(snapshot.artist ?? "")
                        .font(.subheadline)
                        .foregroundStyle(WidgetStyle.muted)
                        .lineLimit(1)
                } else {
                    Text(snapshot.isSignedIn ? "Nothing playing" : "Sign in to Ephyrio")
                        .font(.headline)
                        .foregroundStyle(WidgetStyle.text)
                        .lineLimit(2)
                    Text("Ephyrio")
                        .font(.subheadline)
                        .foregroundStyle(WidgetStyle.muted)
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(WidgetStyle.text)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Previous track"))
                    playbackButton(size: 38)
                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(WidgetStyle.text)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Next track"))
                    Spacer(minLength: 0)
                    Button(intent: ToggleFavoriteIntent()) {
                        Image(systemName: snapshot.isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(snapshot.isFavorite ? WidgetStyle.gold : WidgetStyle.text)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(snapshot.isFavorite ? Text("Remove from favorites") : Text("Add to favorites"))
                }
                .disabled(snapshot.trackID == nil)
            }
        }
        .padding(16)
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if snapshot.trackID != nil {
                Text(snapshot.title ?? "")
                    .font(.headline)
                    .lineLimit(1)
                Text(snapshot.artist ?? "")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: snapshot.isPlaying ? "waveform" : "pause.fill")
                    .font(.caption2)
                    .foregroundStyle(WidgetStyle.accent)
            } else {
                Text(snapshot.isSignedIn ? "Nothing playing" : "Sign in to Ephyrio")
                    .font(.headline)
                    .lineLimit(2)
                Text("Ephyrio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessoryCircular: some View {
        ZStack {
            if snapshot.trackID != nil, snapshot.duration > 0 {
                let progress = min(max(snapshot.elapsed / snapshot.duration, 0), 1)
                Circle()
                    .stroke(WidgetStyle.muted.opacity(0.35), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(WidgetStyle.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Image(systemName: snapshot.trackID == nil ? "music.note" : (snapshot.isPlaying ? "waveform" : "pause.fill"))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(snapshot.trackID == nil ? WidgetStyle.muted : WidgetStyle.text)
        }
        .padding(8)
    }

    private func playbackButton(size: CGFloat) -> some View {
        Button(intent: TogglePlaybackIntent()) {
            Image(systemName: snapshot.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(WidgetStyle.onAccent)
                .frame(width: size, height: size)
                .background(WidgetStyle.accent, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(snapshot.isPlaying ? Text("Pause") : Text("Play"))
    }

    @ViewBuilder
    private func artwork(size: CGFloat, cornerRadius: CGFloat) -> some View {
        Group {
            if let url = WidgetSnapshotStore.standard.artworkURL(named: snapshot.artworkFileName),
               let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    WidgetStyle.ink3
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.34, weight: .semibold))
                        .foregroundStyle(WidgetStyle.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

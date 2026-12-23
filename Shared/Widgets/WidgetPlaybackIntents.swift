#if os(iOS)
import AppIntents
import Foundation

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Play or Pause" }
    static var description: IntentDescription? { IntentDescription("Toggle playback in Ephyrio.") }

    func perform() async throws -> some IntentResult {
        #if EPHYRIO_WIDGET_EXTENSION
        return .result()
        #else
        await MainActor.run {
            EphyrioIntentActions.shared.togglePlayPause()
        }
        return .result()
        #endif
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Next Track" }
    static var description: IntentDescription? { IntentDescription("Skip to the next song in Ephyrio.") }

    func perform() async throws -> some IntentResult {
        #if EPHYRIO_WIDGET_EXTENSION
        return .result()
        #else
        await MainActor.run {
            EphyrioIntentActions.shared.nextTrack()
        }
        return .result()
        #endif
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Previous Track" }
    static var description: IntentDescription? { IntentDescription("Go to the previous song in Ephyrio.") }

    func perform() async throws -> some IntentResult {
        #if EPHYRIO_WIDGET_EXTENSION
        return .result()
        #else
        await MainActor.run {
            EphyrioIntentActions.shared.previousTrack()
        }
        return .result()
        #endif
    }
}

struct ToggleFavoriteIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Toggle Favorite" }
    static var description: IntentDescription? { IntentDescription("Favorite or unfavorite the current song in Ephyrio.") }

    func perform() async throws -> some IntentResult {
        #if EPHYRIO_WIDGET_EXTENSION
        return .result()
        #else
        _ = await Task { @MainActor in
            await EphyrioIntentActions.shared.toggleFavorite()
        }.value
        return .result()
        #endif
    }
}
#endif

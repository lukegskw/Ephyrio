import AppIntents
import Foundation
import JellyCore

@MainActor
final class EphyrioIntentActions {
    var togglePlayPause: @MainActor () -> Void
    var nextTrack: @MainActor () -> Void
    var previousTrack: @MainActor () -> Void
    var toggleFavorite: @MainActor () async -> Bool
    var setSleepTimer: @MainActor (SleepTimerPreset?) -> Void
    var shuffleFavorites: @MainActor () async throws -> Bool
    var playQuery: @MainActor (String, Bool) async throws -> Bool

    static var shared = EphyrioIntentActions.live()

    init(
        togglePlayPause: @escaping @MainActor () -> Void,
        nextTrack: @escaping @MainActor () -> Void,
        previousTrack: @escaping @MainActor () -> Void,
        toggleFavorite: @escaping @MainActor () async -> Bool,
        setSleepTimer: @escaping @MainActor (SleepTimerPreset?) -> Void,
        shuffleFavorites: @escaping @MainActor () async throws -> Bool,
        playQuery: @escaping @MainActor (String, Bool) async throws -> Bool
    ) {
        self.togglePlayPause = togglePlayPause
        self.nextTrack = nextTrack
        self.previousTrack = previousTrack
        self.toggleFavorite = toggleFavorite
        self.setSleepTimer = setSleepTimer
        self.shuffleFavorites = shuffleFavorites
        self.playQuery = playQuery
    }

    static func live() -> EphyrioIntentActions {
        EphyrioIntentActions(
            togglePlayPause: {
                AppEnvironment.shared.player.togglePlayPause()
            },
            nextTrack: {
                AppEnvironment.shared.player.next()
            },
            previousTrack: {
                AppEnvironment.shared.player.previous()
            },
            toggleFavorite: {
                guard let track = AppEnvironment.shared.player.currentTrack else { return false }
                return await AppEnvironment.shared.setFavorite(id: track.id, wanted: !track.isFavorite)
            },
            setSleepTimer: { preset in
                if let preset {
                    AppEnvironment.shared.sleepTimer.start(preset)
                } else {
                    AppEnvironment.shared.sleepTimer.cancel()
                }
            },
            shuffleFavorites: {
                guard let session = AppEnvironment.shared.auth.session else { return false }
                let page = try await AppEnvironment.shared.libraryClient(for: session)
                    .libraryPage(LibraryContent(kind: .tracks, favoritesOnly: true), startIndex: 0, limit: 200)
                let tracks = page.items.compactMap { entry -> Track? in
                    guard case .track(let track)? = entry else { return nil }
                    return track
                }
                guard !tracks.isEmpty else { return false }
                return try await AppEnvironment.shared.play(.tracks(tracks, startingAt: nil, shuffled: true), for: session)
            },
            playQuery: { query, shuffled in
                let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !term.isEmpty, let session = AppEnvironment.shared.auth.session else { return false }
                let results = try await AppEnvironment.shared.libraryClient(for: session)
                    .withoutCache()
                    .search(term, limit: 50)
                guard let selection = SiriMediaSelection.matches(in: results, name: term, kind: nil, artist: nil).first else {
                    return false
                }
                return try await AppEnvironment.shared.play(selection.request(shuffled: shuffled), for: session)
            }
        )
    }
}

enum SleepTimerPresetOption: String, AppEnum {
    case minutes5
    case minutes15
    case minutes30
    case minutes45
    case minutes60
    case endOfTrack
    case off

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sleep timer"

    static let caseDisplayRepresentations: [SleepTimerPresetOption: DisplayRepresentation] = [
        .minutes5: "5 minutes",
        .minutes15: "15 minutes",
        .minutes30: "30 minutes",
        .minutes45: "45 minutes",
        .minutes60: "1 hour",
        .endOfTrack: "End of track",
        .off: "Off",
    ]

    var preset: SleepTimerPreset? {
        switch self {
        case .minutes5: .minutes5
        case .minutes15: .minutes15
        case .minutes30: .minutes30
        case .minutes45: .minutes45
        case .minutes60: .minutes60
        case .endOfTrack: .endOfTrack
        case .off: nil
        }
    }
}

struct SetSleepTimerIntent: AppIntent {
    static var title: LocalizedStringResource { "Set Sleep Timer" }
    static var description: IntentDescription? { IntentDescription("Set a sleep timer for playback in Ephyrio.") }

    @Parameter(title: "Duration")
    var duration: SleepTimerPresetOption

    func perform() async throws -> some IntentResult {
        let preset = duration.preset
        await MainActor.run {
            EphyrioIntentActions.shared.setSleepTimer(preset)
        }
        return .result()
    }
}

struct ShuffleFavoritesIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Shuffle Favorites" }
    static var description: IntentDescription? { IntentDescription("Shuffle and play your favorite songs in Ephyrio.") }

    func perform() async throws -> some IntentResult {
        _ = try await Task { @MainActor in
            try await EphyrioIntentActions.shared.shuffleFavorites()
        }.value
        return .result()
    }
}

struct PlayMusicIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Play Music" }
    static var description: IntentDescription? { IntentDescription("Search and play music in Ephyrio.") }

    @Parameter(title: "Search")
    var query: String

    @Parameter(title: "Shuffle", default: false)
    var shuffled: Bool

    func perform() async throws -> some IntentResult {
        let term = query
        let shuffle = shuffled
        _ = try await Task { @MainActor in
            try await EphyrioIntentActions.shared.playQuery(term, shuffle)
        }.value
        return .result()
    }
}

struct EphyrioAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TogglePlaybackIntent(),
            phrases: [
                "\(.applicationName) play or pause",
                "\(.applicationName) toggle playback",
            ],
            shortTitle: "Play or Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: NextTrackIntent(),
            phrases: [
                "\(.applicationName) next track",
                "Skip to the next track in \(.applicationName)",
            ],
            shortTitle: "Next Track",
            systemImageName: "forward.fill"
        )
        AppShortcut(
            intent: ShuffleFavoritesIntent(),
            phrases: [
                "\(.applicationName) shuffle favorites",
                "Shuffle my favorites in \(.applicationName)",
            ],
            shortTitle: "Shuffle Favorites",
            systemImageName: "shuffle"
        )
        AppShortcut(
            intent: SetSleepTimerIntent(),
            phrases: [
                "Set a sleep timer in \(.applicationName)",
                "\(.applicationName) sleep timer",
            ],
            shortTitle: "Set Sleep Timer",
            systemImageName: "moon.zzz"
        )
        AppShortcut(
            intent: PlayMusicIntent(),
            phrases: [
                "Play music in \(.applicationName)",
                "\(.applicationName) play music",
            ],
            shortTitle: "Play Music",
            systemImageName: "music.note"
        )
    }
}

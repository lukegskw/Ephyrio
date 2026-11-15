import Intents
import JellyCore

/// In-app SiriKit handling shares AppEnvironment's player and credentials; no extension/player process.
/// System callbacks are nonisolated: only value snapshots cross to the main actor.
@MainActor
final class SiriMediaIntentHandler: NSObject, INPlayMediaIntentHandling {
    struct Request: Sendable {
        let identifier: String?
        let name: String?
        let artist: String?
        let album: String?
        let kind: SiriMediaSelection.Kind?
        let supported: Bool
        let resume: Bool
        let shuffle: Bool?
        let repeatMode: RepeatMode?

        nonisolated init(_ intent: INPlayMediaIntent) {
            let item = intent.mediaItems?.first ?? intent.mediaContainer
            let type = intent.mediaSearch?.mediaType ?? item?.type ?? .unknown
            identifier = Self.text(item?.identifier, intent.mediaSearch?.mediaIdentifier)
            name = Self.text(intent.mediaSearch?.mediaName, item?.title,
                             type == .album ? intent.mediaSearch?.albumName : nil, intent.mediaSearch?.artistName)
            artist = Self.text(intent.mediaSearch?.artistName, item?.artist)
            album = Self.text(intent.mediaSearch?.albumName)
            switch type { case .song: kind = .song; case .album: kind = .album; case .artist: kind = .artist
            case .playlist: kind = .playlist; default: kind = nil }
            supported = [.song, .album, .artist, .playlist, .unknown, .music].contains(type)
                && (intent.mediaSearch?.genreNames?.isEmpty ?? true)
                && (intent.mediaSearch?.moodNames?.isEmpty ?? true)
                && intent.mediaSearch?.releaseDate == nil
                && (intent.mediaItems?.count ?? 0) <= 1
                && [.unknown, .now].contains(intent.playbackQueueLocation)
                && (intent.playbackSpeed == nil || intent.playbackSpeed == 1)
            resume = intent.resumePlayback == true || (name == nil && identifier == nil)
            shuffle = intent.playShuffled
            switch intent.playbackRepeatMode { case .all: repeatMode = .all; case .one: repeatMode = .one
            case .none: repeatMode = .off; default: repeatMode = nil }
        }
        nonisolated private static func text(_ values: String?...) -> String? {
            values.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        }
    }
    struct Resolved: Sendable { let identifier: String; let selection: SiriMediaSelection }
    enum Resolution: Sendable { case login, needsValue, unsupported, unavailable, choices([Resolved]) }
    typealias Play = @MainActor (PlaybackRequest, UserSession, Int, @escaping @MainActor () -> Bool) async throws -> Bool

    private let session: @MainActor () -> UserSession?
    private let playbackRevision: @MainActor () -> Int
    private let search: @MainActor (UserSession, String) async throws -> SearchResults
    private let play: Play
    private let resume: @MainActor () -> Bool
    private let options: @MainActor (Bool?, RepeatMode?) -> Void
    private var resolved: [String: (UserSession, SiriMediaSelection)] = [:]
    private var generation = 0

    init(session: @escaping @MainActor () -> UserSession?,
         playbackRevision: @escaping @MainActor () -> Int = { 0 },
         search: @escaping @MainActor (UserSession, String) async throws -> SearchResults,
         play: @escaping Play, resume: @escaping @MainActor () -> Bool,
         options: @escaping @MainActor (Bool?, RepeatMode?) -> Void = { _, _ in }) {
        self.session = session; self.playbackRevision = playbackRevision; self.search = search; self.play = play; self.resume = resume; self.options = options
    }

    static func live() -> SiriMediaIntentHandler {
        let environment = AppEnvironment.shared
        return Self(session: { environment.auth.session }, playbackRevision: { environment.playbackRequestRevision }, search: { session, term in
            try await environment.libraryClient(for: session).withoutCache().search(term, limit: 50)
        }, play: { request, session, revision, current in
            try await environment.play(request, for: session, expectedRevision: revision, isCurrent: current)
        }, resume: {
            guard environment.player.currentTrack != nil else { return false }
            environment.player.play()
            return true
        }, options: { shuffle, repeatMode in
            if let shuffle { environment.player.setShuffle(shuffle) }
            if let repeatMode { environment.player.setRepeat(repeatMode) }
        })
    }

    func resolve(_ request: Request) async -> Resolution {
        guard let expected = session() else { resolved.removeAll(); return .login }
        guard request.supported else { return .unsupported }
        if let identifier = request.identifier {
            if let (account, selection) = resolved[identifier] {
                guard account == expected else { return .unavailable }
                return .choices([Resolved(identifier: identifier, selection: selection)])
            }
            // Siri may supply an identifier from its catalog. It is not one of our resolved handles; search the
            // supplied name instead. Unknown JellyBeat handles remain rejected, including across account changes.
            if identifier.hasPrefix("jellybeat:") { return .unavailable }
        }
        guard let name = request.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return .needsValue }
        do {
            let results = try await search(expected, name)
            guard !Task.isCancelled, session() == expected else { return .login }
            let choices = SiriMediaSelection.matches(in: results, name: name, kind: request.kind,
                                                     artist: request.kind == .artist ? nil : request.artist,
                                                     album: request.kind == .album || request.kind == .artist ? nil : request.album)
            // Keep only bounded, account-scoped opaque handles. Never put tokens or server URLs into Siri identifiers.
            if resolved.count > 64 { resolved.removeAll() }
            return .choices(choices.map { selection in
                let id = "jellybeat:" + UUID().uuidString
                resolved[id] = (expected, selection)
                return Resolved(identifier: id, selection: selection)
            })
        } catch { return session() == expected ? .unavailable : .login }
    }

    func perform(_ request: Request) async -> INPlayMediaIntentResponseCode {
        guard let expected = session() else { return .failureRequiringAppLaunch }
        guard request.supported else { return .failureUnknownMediaType }
        generation += 1
        let current = generation
        let playbackRevision = self.playbackRevision()
        if request.resume, request.identifier == nil, request.name == nil {
            guard resume() else { return .failureNoUnplayedContent }
            options(request.shuffle, request.repeatMode)
            return .success
        }
        guard case .choices(let choices) = await resolve(request), choices.count == 1,
              generation == current, session() == expected,
              self.playbackRevision() == playbackRevision else { return .failure }
        do {
            let played = try await play(choices[0].selection.request(shuffled: request.shuffle == true), expected, playbackRevision) { [weak self] in
                self?.session() == expected && self?.generation == current && !Task.isCancelled
            }
            guard played, generation == current, session() == expected, !Task.isCancelled else { return .failure }
            options(request.shuffle, request.repeatMode)
            return .success
        } catch { return session() == expected ? .failure : .failureRequiringAppLaunch }
    }

    nonisolated func resolveMediaItems(for intent: INPlayMediaIntent) async -> [INPlayMediaMediaItemResolutionResult] {
        let request = Request(intent)
        switch await resolve(request) {
        case .login: return [.unsupported(forReason: .loginRequired)]
        case .unsupported: return [.unsupported(forReason: .unsupportedMediaType)]
        case .unavailable: return [.unsupported(forReason: .serviceUnavailable)]
        case .needsValue: return request.resume ? [.notRequired()] : [.needsValue()]
        case .choices(let choices):
            let items = choices.map { choice in
                let type: INMediaItemType
                switch choice.selection.kind { case .song: type = .song; case .album: type = .album
                case .artist: type = .artist; case .playlist: type = .playlist }
                return INMediaItem(identifier: choice.identifier, title: choice.selection.title, type: type,
                                   artwork: nil, artist: choice.selection.artist)
            }
            if items.isEmpty { return [.unsupported()] }
            if items.count == 1 { return [.success(with: items[0])] }
            return [.disambiguation(with: items)]
        }
    }

    nonisolated func confirm(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let request = Request(intent)
        let signedIn = await session() != nil
        return INPlayMediaIntentResponse(code: !signedIn ? .failureRequiringAppLaunch : request.supported ? .ready : .failureUnknownMediaType,
                                         userActivity: nil)
    }
    nonisolated func handle(intent: INPlayMediaIntent) async -> INPlayMediaIntentResponse {
        let request = Request(intent)
        return await INPlayMediaIntentResponse(code: perform(request), userActivity: nil)
    }
}

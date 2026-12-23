import Foundation
import Observation

@MainActor
@Observable
public final class RemoteSessionController {
    public private(set) var sessions: [RemoteSession] = []
    public private(set) var isLoading = false
    public private(set) var activeSessionID: String?
    public private(set) var lastError: String?

    @ObservationIgnored private let fetchSessions: @Sendable () async throws -> [RemoteSession]
    @ObservationIgnored private let sendPlay: @Sendable (String, [String], RemotePlayCommand, Int?, TimeInterval?) async throws -> Void
    @ObservationIgnored private let sendPlaystate: @Sendable (String, RemotePlaystateCommand, TimeInterval?) async throws -> Void

    public init(
        fetchSessions: @escaping @Sendable () async throws -> [RemoteSession],
        sendPlay: @escaping @Sendable (String, [String], RemotePlayCommand, Int?, TimeInterval?) async throws -> Void,
        sendPlaystate: @escaping @Sendable (String, RemotePlaystateCommand, TimeInterval?) async throws -> Void
    ) {
        self.fetchSessions = fetchSessions
        self.sendPlay = sendPlay
        self.sendPlaystate = sendPlaystate
    }

    public static func live(client: RemoteSessionClient) -> RemoteSessionController {
        RemoteSessionController(
            fetchSessions: { try await client.controllableSessions() },
            sendPlay: { sessionID, itemIDs, command, startIndex, startPositionSeconds in
                try await client.sendPlay(
                    sessionID: sessionID,
                    itemIDs: itemIDs,
                    command: command,
                    startIndex: startIndex,
                    startPositionSeconds: startPositionSeconds
                )
            },
            sendPlaystate: { sessionID, command, seekSeconds in
                try await client.sendPlaystate(sessionID: sessionID, command: command, seekSeconds: seekSeconds)
            }
        )
    }

    public func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            sessions = try await fetchSessions()
            lastError = nil
        } catch is CancellationError {
        } catch {
            lastError = UserFacingError.message(error)
        }
    }

    public func handoff(to session: RemoteSession, from player: PlayerEngine) async -> Bool {
        let itemIDs = player.queue.map(\.id)
        guard !itemIDs.isEmpty else { return false }
        let startIndex = player.currentIndex
        let startPosition = player.elapsed
        do {
            try await sendPlay(session.id, itemIDs, .playNow, startIndex, startPosition)
            player.pause()
            activeSessionID = session.id
            lastError = nil
            return true
        } catch {
            lastError = UserFacingError.message(error)
            return false
        }
    }

    public func send(_ command: RemotePlaystateCommand, to session: RemoteSession) async -> Bool {
        do {
            try await sendPlaystate(session.id, command, nil)
            if command == .stop, activeSessionID == session.id {
                activeSessionID = nil
            }
            lastError = nil
            return true
        } catch {
            lastError = UserFacingError.message(error)
            return false
        }
    }

    public func clear() {
        sessions = []
        activeSessionID = nil
        lastError = nil
        isLoading = false
    }
}

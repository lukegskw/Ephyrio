import Foundation
import JellyfinAPI

/// Sends playback reports to the signed-in server. Bodies are built with the SDK's own types, so the field names and
/// enum values are exactly what the server's API expects.
public struct PlaybackReportClient: PlaybackReportSending {
    private let isCurrent: (@Sendable (UserSession) async -> Bool)?
    private let requester: AuthenticatedRequester

    public init(session: UserSession, client: ClientInfo, urlSession: URLSession = .shared,
                onUnauthorized: (@Sendable (UserSession) -> Void)? = nil,
                isCurrent: (@Sendable (UserSession) async -> Bool)? = nil) {
        self.isCurrent = isCurrent
        requester = AuthenticatedRequester(session: session, client: client, urlSession: urlSession, onUnauthorized: onUnauthorized)
    }

    public func belongs(to session: UserSession) -> Bool { requester.session == session }
    public func send(_ report: PlaybackReport) async throws {
        try Task.checkCancellation()
        if let isCurrent, !(await isCurrent(requester.session)) { throw CancellationError() }
        let path: String
        let body: Data
        switch report {
        case .started(let info):
            path = "/Sessions/Playing"
            body = try JSONEncoder().encode(Self.stateInfo(info))
        case .progress(let info):
            path = "/Sessions/Playing/Progress"
            body = try JSONEncoder().encode(Self.stateInfo(info))
        case .stopped(let info):
            path = "/Sessions/Playing/Stopped"
            body = try JSONEncoder().encode(PlaybackStopInfo(
                itemID: info.itemID, mediaSourceID: info.itemID, playSessionID: info.playSessionID,
                positionTicks: info.positionTicks))
        }
        guard let url = requester.url(path: path) else { throw LibraryError.invalidResponse }
        try await requester.send(requester.request(url: url, method: "POST", body: body))
    }

    static func stateInfo(_ info: PlaybackReportInfo) -> PlaybackStateInfo {
        PlaybackStateInfo(
            canSeek: true,
            isMuted: false,
            isPaused: info.isPaused,
            itemID: info.itemID,
            mediaSourceID: info.itemID,      // for music the media source id is the item id
            playMethod: Self.playMethod(info.playMethod),
            playSessionID: info.playSessionID,
            playbackOrder: info.isShuffled ? .shuffle : .default,
            positionTicks: info.positionTicks,
            repeatMode: Self.repeatMode(info.repeatMode)
        )
    }

    private static func playMethod(_ method: ReportedPlayMethod) -> PlayMethod {
        switch method {
        case .directPlay: .directPlay
        case .directStream: .directStream
        case .transcode: .transcode
        }
    }

    private static func repeatMode(_ mode: RepeatMode) -> JellyfinAPI.RepeatMode {
        switch mode {
        case .off: .repeatNone
        case .all: .repeatAll
        case .one: .repeatOne
        }
    }
}

import Foundation

public struct RemoteSessionClient: Sendable {
    private let requester: AuthenticatedRequester

    public init(
        session: UserSession,
        client: ClientInfo,
        urlSession: URLSession = .shared,
        onUnauthorized: (@Sendable (UserSession) -> Void)? = nil
    ) {
        requester = AuthenticatedRequester(session: session, client: client, urlSession: urlSession, onUnauthorized: onUnauthorized)
    }

    public func reportCapabilities() async throws {
        guard let url = requester.url(path: "/Sessions/Capabilities/Full") else { throw LibraryError.invalidResponse }
        struct Body: Encodable {
            let playableMediaTypes: [String]
            let supportsMediaControl: Bool
            let supportsPersistentIdentifier: Bool
            let supportedCommands: [String]
            enum CodingKeys: String, CodingKey {
                case playableMediaTypes = "PlayableMediaTypes"
                case supportsMediaControl = "SupportsMediaControl"
                case supportsPersistentIdentifier = "SupportsPersistentIdentifier"
                case supportedCommands = "SupportedCommands"
            }
        }
        let body = try JSONEncoder().encode(Body(
            playableMediaTypes: ["Audio"],
            supportsMediaControl: true,
            supportsPersistentIdentifier: true,
            supportedCommands: ["PlayState", "PlayNext", "PlayMediaSource", "Play"]
        ))
        try await requester.send(requester.request(url: url, method: "POST", body: body))
    }

    public func controllableSessions() async throws -> [RemoteSession] {
        guard let url = requester.url(path: "/Sessions", query: [
            ("controllableByUserId", requester.session.userID),
            ("activeWithinSeconds", "300"),
        ]) else { throw LibraryError.invalidResponse }
        let data = try await requester.send(requester.request(url: url, method: "GET"))
        guard let dtos = try? JSONDecoder().decode([RemoteSessionDTO].self, from: data) else {
            throw LibraryError.invalidResponse
        }
        let ownDeviceID = requester.client.deviceId
        return dtos.compactMap { dto -> RemoteSession? in
            guard let id = dto.id, !id.isEmpty,
                  dto.deviceID != ownDeviceID,
                  dto.supportsRemoteControl == true || dto.supportsMediaControl == true || dto.capabilities?.supportsMediaControl == true else { return nil }
            let playable = dto.playableMediaTypes ?? dto.capabilities?.playableMediaTypes ?? []
            if !playable.isEmpty && !playable.contains(where: { $0.caseInsensitiveCompare("Audio") == .orderedSame }) { return nil }
            let item = dto.nowPlayingItem
            return RemoteSession(
                id: id,
                deviceID: dto.deviceID ?? "",
                deviceName: dto.deviceName ?? "",
                clientName: dto.client ?? "",
                userName: dto.userName,
                supportsMediaControl: true,
                nowPlayingTitle: item?.name,
                nowPlayingArtist: item?.artists?.first ?? item?.albumArtist,
                isPaused: dto.playState?.isPaused ?? false
            )
        }.sorted { $0.deviceName.localizedCaseInsensitiveCompare($1.deviceName) == .orderedAscending }
    }

    public func sendPlay(
        sessionID: String,
        itemIDs: [String],
        command: RemotePlayCommand = .playNow,
        startIndex: Int? = nil,
        startPositionSeconds: TimeInterval? = nil
    ) async throws {
        guard !sessionID.isEmpty else { throw LibraryError.invalidResponse }
        let ids = Array(itemIDs.filter { !$0.isEmpty }.prefix(200))
        guard !ids.isEmpty else { throw LibraryError.invalidResponse }
        var query: [(String, String)] = [
            ("playCommand", command.rawValue),
            ("itemIds", ids.joined(separator: ",")),
        ]
        if let startIndex, startIndex >= 0 {
            query.append(("startIndex", String(startIndex)))
        }
        if let startPositionSeconds, startPositionSeconds.isFinite, startPositionSeconds > 0 {
            query.append(("startPositionTicks", String(Int(max(0, startPositionSeconds) * 10_000_000))))
        }
        guard let url = requester.url(path: "/Sessions/\(URLEncoding.component(sessionID))/Playing", query: query) else {
            throw LibraryError.invalidResponse
        }
        try await requester.send(requester.request(url: url, method: "POST"))
    }

    public func sendPlaystate(
        sessionID: String,
        command: RemotePlaystateCommand,
        seekSeconds: TimeInterval? = nil
    ) async throws {
        guard !sessionID.isEmpty else { throw LibraryError.invalidResponse }
        var query: [(String, String)] = [("controllingUserId", requester.session.userID)]
        if command == .seek, let seekSeconds, seekSeconds.isFinite {
            query.append(("seekPositionTicks", String(Int(max(0, seekSeconds) * 10_000_000))))
        }
        guard let url = requester.url(path: "/Sessions/\(URLEncoding.component(sessionID))/Playing/\(command.rawValue)", query: query) else {
            throw LibraryError.invalidResponse
        }
        try await requester.send(requester.request(url: url, method: "POST"))
    }

    public func webSocketRequest() -> URLRequest? {
        guard let url = webSocketURL() else { return nil }
        var request = URLRequest(url: url)
        request.setValue(requester.client.authorizationHeader(token: requester.session.accessToken), forHTTPHeaderField: "Authorization")
        return request
    }

    public func webSocketURL() -> URL? {
        guard var components = URLComponents(url: requester.session.serverURL, resolvingAgainstBaseURL: false) else { return nil }
        switch components.scheme?.lowercased() {
        case "https": components.scheme = "wss"
        case "http": components.scheme = "ws"
        default: return nil
        }
        var basePath = components.percentEncodedPath
        while basePath.hasSuffix("/") {
            basePath.removeLast()
        }
        components.percentEncodedPath = basePath + "/socket"
        components.percentEncodedQuery = "api_key=\(URLEncoding.component(requester.session.accessToken))&deviceId=\(URLEncoding.component(requester.client.deviceId))"
        return components.url
    }
}

private struct RemoteSessionDTO: Decodable {
    struct CapabilitiesDTO: Decodable {
        let supportsMediaControl: Bool?
        let playableMediaTypes: [String]?
        enum CodingKeys: String, CodingKey {
            case supportsMediaControl = "SupportsMediaControl"
            case playableMediaTypes = "PlayableMediaTypes"
        }
    }

    struct NowPlayingDTO: Decodable {
        let name: String?
        let artists: [String]?
        let albumArtist: String?
        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case artists = "Artists"
            case albumArtist = "AlbumArtist"
        }
    }

    struct PlayStateDTO: Decodable {
        let isPaused: Bool?
        enum CodingKeys: String, CodingKey { case isPaused = "IsPaused" }
    }

    let id: String?
    let deviceID: String?
    let deviceName: String?
    let client: String?
    let userName: String?
    let supportsMediaControl: Bool?
    let supportsRemoteControl: Bool?
    let playableMediaTypes: [String]?
    let capabilities: CapabilitiesDTO?
    let nowPlayingItem: NowPlayingDTO?
    let playState: PlayStateDTO?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case deviceID = "DeviceId"
        case deviceName = "DeviceName"
        case client = "Client"
        case userName = "UserName"
        case supportsMediaControl = "SupportsMediaControl"
        case supportsRemoteControl = "SupportsRemoteControl"
        case playableMediaTypes = "PlayableMediaTypes"
        case capabilities = "Capabilities"
        case nowPlayingItem = "NowPlayingItem"
        case playState = "PlayState"
    }
}

import Foundation

public struct RemoteSession: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let deviceID: String
    public let deviceName: String
    public let clientName: String
    public let userName: String?
    public let supportsMediaControl: Bool
    public let nowPlayingTitle: String?
    public let nowPlayingArtist: String?
    public let isPaused: Bool

    public init(
        id: String,
        deviceID: String,
        deviceName: String,
        clientName: String,
        userName: String? = nil,
        supportsMediaControl: Bool,
        nowPlayingTitle: String? = nil,
        nowPlayingArtist: String? = nil,
        isPaused: Bool = false
    ) {
        self.id = id
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.clientName = clientName
        self.userName = userName
        self.supportsMediaControl = supportsMediaControl
        self.nowPlayingTitle = nowPlayingTitle
        self.nowPlayingArtist = nowPlayingArtist
        self.isPaused = isPaused
    }
}

public enum RemotePlayCommand: String, Codable, Sendable {
    case playNow = "PlayNow"
    case playNext = "PlayNext"
    case playLast = "PlayLast"
}

public enum RemotePlaystateCommand: String, Codable, Sendable {
    case playPause = "PlayPause"
    case pause = "Pause"
    case unpause = "Unpause"
    case stop = "Stop"
    case nextTrack = "NextTrack"
    case previousTrack = "PreviousTrack"
    case seek = "Seek"
}

public enum RemoteControlMessage: Equatable, Sendable {
    case play(command: RemotePlayCommand, itemIDs: [String], startIndex: Int?, startPositionSeconds: TimeInterval?)
    case playstate(command: RemotePlaystateCommand, seekSeconds: TimeInterval?)
    case keepAlive
    case forceKeepAlive(intervalSeconds: TimeInterval)
}

public enum RemoteControlParser {
    private struct Header: Decodable {
        let messageType: String
        enum CodingKeys: String, CodingKey { case messageType = "MessageType" }
    }

    private struct PlayPayload: Decodable {
        let playCommand: String?
        let itemIds: [String]?
        let startIndex: Int?
        let startPositionTicks: Int?
        enum CodingKeys: String, CodingKey {
            case playCommand = "PlayCommand"
            case itemIds = "ItemIds"
            case startIndex = "StartIndex"
            case startPositionTicks = "StartPositionTicks"
        }
    }

    private struct PlayEnvelope: Decodable {
        let data: PlayPayload?
        enum CodingKeys: String, CodingKey { case data = "Data" }
    }

    private struct PlaystatePayload: Decodable {
        let command: String?
        let seekPositionTicks: Int?
        enum CodingKeys: String, CodingKey {
            case command = "Command"
            case seekPositionTicks = "SeekPositionTicks"
        }
    }

    private struct PlaystateEnvelope: Decodable {
        let data: PlaystatePayload?
        enum CodingKeys: String, CodingKey { case data = "Data" }
    }

    private struct ForceKeepAliveEnvelope: Decodable {
        let data: Double?
        enum CodingKeys: String, CodingKey { case data = "Data" }
    }

    private static let ticksPerSecond = 10_000_000.0

    public static func parse(_ data: Data) -> RemoteControlMessage? {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { return nil }
        switch header.messageType {
        case "KeepAlive":
            return .keepAlive
        case "ForceKeepAlive":
            let envelope = try? decoder.decode(ForceKeepAliveEnvelope.self, from: data)
            if let value = envelope?.data, value.isFinite, value > 0 {
                return .forceKeepAlive(intervalSeconds: value)
            }
            return .keepAlive
        case "Play":
            guard let envelope = try? decoder.decode(PlayEnvelope.self, from: data),
                  let payload = envelope.data,
                  let rawCommand = payload.playCommand,
                  let command = RemotePlayCommand(rawValue: rawCommand) else { return nil }
            let itemIDs = (payload.itemIds ?? []).filter { !$0.isEmpty }
            guard !itemIDs.isEmpty else { return nil }
            let startPosition = payload.startPositionTicks.map { Double($0) / ticksPerSecond }
            return .play(command: command, itemIDs: itemIDs, startIndex: payload.startIndex, startPositionSeconds: startPosition)
        case "Playstate":
            guard let envelope = try? decoder.decode(PlaystateEnvelope.self, from: data),
                  let payload = envelope.data,
                  let rawCommand = payload.command,
                  let command = RemotePlaystateCommand(rawValue: rawCommand) else { return nil }
            let seek = payload.seekPositionTicks.map { Double($0) / ticksPerSecond }
            return .playstate(command: command, seekSeconds: seek)
        default:
            return nil
        }
    }
}

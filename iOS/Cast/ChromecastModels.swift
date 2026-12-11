import Foundation
import JellyCore

struct CastDevice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let modelName: String?
}

struct CastTrackMetadata: Sendable, Equatable {
    let title: String
    let artist: String
    let album: String?
    let artworkURL: URL?
    let duration: TimeInterval
}

@MainActor
protocol ChromecastDriver: AnyObject {
    var onDevicesChanged: (@MainActor ([CastDevice]) -> Void)? { get set }
    var onSessionConnected: (@MainActor (CastDevice, any PlaybackBackend) -> Void)? { get set }
    var onSessionDisconnected: (@MainActor (String?) -> Void)? { get set }
    var onVolumeChanged: (@MainActor (Double) -> Void)? { get set }

    func startDiscovery()
    func connect(deviceID: String)
    func disconnect()
    func setVolume(_ volume: Double)
}

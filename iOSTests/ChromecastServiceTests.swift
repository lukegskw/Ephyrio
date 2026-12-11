import Foundation
import JellyCore
import Testing
@testable import Ephyrio

@MainActor
private final class FakeCastDriver: ChromecastDriver {
    var onDevicesChanged: (@MainActor ([CastDevice]) -> Void)?
    var onSessionConnected: (@MainActor (CastDevice, any PlaybackBackend) -> Void)?
    var onSessionDisconnected: (@MainActor (String?) -> Void)?
    var onVolumeChanged: (@MainActor (Double) -> Void)?

    var discoveryStarted = false
    var connectedIDs: [String] = []
    var disconnectCount = 0
    var setVolumes: [Double] = []

    func startDiscovery() { discoveryStarted = true }
    func connect(deviceID: String) { connectedIDs.append(deviceID) }
    func disconnect() { disconnectCount += 1 }
    func setVolume(_ volume: Double) { setVolumes.append(volume) }
}

@MainActor
private final class StubRemoteBackend: PlaybackBackend {
    var onEvent: (@MainActor (PlaybackEvent) -> Void)?
    var volume: Float = 1
    func load(current: URL, next: URL?, autoplay: Bool) {}
    func setNext(_ url: URL?) {}
    func play() {}
    func pause() {}
    func seek(to seconds: TimeInterval) async {}
    func stop() {}
}

@MainActor
@Suite struct ChromecastServiceTests {
    @Test func builtAppDeclaresBonjourServicesWithoutBluetoothPermission() throws {
        let services = try #require(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String])
        #expect(services.contains("_googlecast._tcp"))
        #expect(services.contains("_CC1AD845._googlecast._tcp"))
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") == nil)
    }

    @Test func discoveryConnectDisconnectAndVolumeUpdateServiceState() {
        let driver = FakeCastDriver()
        let service = ChromecastService(driver: driver)
        let device = CastDevice(id: "dev-1", name: "Living Room", modelName: "Nest Audio")

        var connectedEvents = 0
        var disconnectedEvents = 0
        service.onConnected = { _, _ in connectedEvents += 1 }
        service.onDisconnected = { disconnectedEvents += 1 }

        service.startDiscovery()
        #expect(driver.discoveryStarted)

        driver.onDevicesChanged?([device])
        #expect(service.devices == [device])

        service.connect(to: device)
        #expect(service.isConnecting)
        #expect(driver.connectedIDs == ["dev-1"])

        driver.onSessionConnected?(device, StubRemoteBackend())
        #expect(!service.isConnecting)
        #expect(service.isConnected)
        #expect(service.connectedDevice == device)
        #expect(connectedEvents == 1)

        service.setVolume(1.5)
        #expect(service.volume == 1.0)
        #expect(driver.setVolumes.last == 1.0)

        driver.onVolumeChanged?(0.35)
        #expect(abs(service.volume - 0.35) < 0.001)

        service.disconnect()
        #expect(driver.disconnectCount == 1)
        driver.onSessionDisconnected?(nil)
        #expect(!service.isConnected)
        #expect(service.connectedDevice == nil)
        #expect(disconnectedEvents == 1)

        driver.onSessionDisconnected?("Connection lost")
        #expect(service.lastError == "Connection lost")
        service.clearError()
        #expect(service.lastError == nil)
    }
}

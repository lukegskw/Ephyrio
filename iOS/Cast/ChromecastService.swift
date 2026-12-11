import Foundation
import GoogleCast
import JellyCore
import Observation

/// Manages Chromecast device discovery, connection lifecycle, and device volume for iOS.
@MainActor
@Observable
final class ChromecastService {
    private(set) var devices: [CastDevice] = []
    private(set) var connectedDevice: CastDevice?
    private(set) var isConnecting = false
    private(set) var volume: Double = 1.0
    private(set) var lastError: String?

    var isConnected: Bool { connectedDevice != nil }

    @ObservationIgnored var onConnected: (@MainActor (CastDevice, any PlaybackBackend) -> Void)?
    @ObservationIgnored var onDisconnected: (@MainActor () -> Void)?
    @ObservationIgnored private let driver: any ChromecastDriver

    init(driver: any ChromecastDriver) {
        self.driver = driver
        driver.onDevicesChanged = { [weak self] devices in
            self?.devices = devices
        }
        driver.onSessionConnected = { [weak self] device, backend in
            guard let self else { return }
            self.isConnecting = false
            self.connectedDevice = device
            self.lastError = nil
            self.onConnected?(device, backend)
        }
        driver.onSessionDisconnected = { [weak self] message in
            guard let self else { return }
            let wasActive = self.connectedDevice != nil
            self.isConnecting = false
            self.connectedDevice = nil
            if let message, !message.isEmpty {
                self.lastError = message
            }
            if wasActive {
                self.onDisconnected?()
            }
        }
        driver.onVolumeChanged = { [weak self] level in
            self?.volume = min(max(level, 0), 1)
        }
    }

    func startDiscovery() {
        driver.startDiscovery()
    }

    func connect(to device: CastDevice) {
        lastError = nil
        isConnecting = true
        driver.connect(deviceID: device.id)
    }

    func disconnect() {
        isConnecting = false
        driver.disconnect()
    }

    func setVolume(_ value: Double) {
        guard value.isFinite else { return }
        let clamped = min(max(value, 0), 1)
        volume = clamped
        driver.setVolume(clamped)
    }

    func clearError() {
        lastError = nil
    }
}

/// Real Google Cast SDK driver using the Default Media Receiver (`CC1AD845`) over Wi-Fi/Bonjour only.
@MainActor
final class GoogleCastDriver: NSObject, ChromecastDriver {
    var onDevicesChanged: (@MainActor ([CastDevice]) -> Void)?
    var onSessionConnected: (@MainActor (CastDevice, any PlaybackBackend) -> Void)?
    var onSessionDisconnected: (@MainActor (String?) -> Void)?
    var onVolumeChanged: (@MainActor (Double) -> Void)?

    var metadataProvider: (@MainActor () -> CastTrackMetadata?)?

    private var configured = false
    private var discoveredDevices: [String: GCKDevice] = [:]

    func startDiscovery() {
        configureIfNeeded()
        GCKCastContext.sharedInstance().discoveryManager.startDiscovery()
        refreshDevices()
    }

    func connect(deviceID: String) {
        configureIfNeeded()
        guard let device = discoveredDevices[deviceID] else {
            onSessionDisconnected?("Chromecast device is no longer available.")
            return
        }
        GCKCastContext.sharedInstance().sessionManager.startSession(with: device)
    }

    func disconnect() {
        guard configured else { return }
        GCKCastContext.sharedInstance().sessionManager.endSessionAndStopCasting(true)
    }

    func setVolume(_ volume: Double) {
        guard configured, let session = GCKCastContext.sharedInstance().sessionManager.currentCastSession else { return }
        session.setDeviceVolume(Float(volume))
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        let criteria = GCKDiscoveryCriteria(applicationID: kGCKDefaultMediaReceiverApplicationID)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        options.physicalVolumeButtonsWillControlDeviceVolume = true
        options.disableDiscoveryAutostart = false
        GCKCastContext.setSharedInstanceWith(options)
        let context = GCKCastContext.sharedInstance()
        context.discoveryManager.add(self)
        context.sessionManager.add(self)
    }

    private func refreshDevices() {
        guard configured else { return }
        let manager = GCKCastContext.sharedInstance().discoveryManager
        var map: [String: GCKDevice] = [:]
        var snapshot: [CastDevice] = []
        for index in 0..<manager.deviceCount {
            let device = manager.device(at: index)
            map[device.deviceID] = device
            snapshot.append(CastDevice(id: device.deviceID, name: device.friendlyName ?? "Chromecast", modelName: device.modelName))
        }
        discoveredDevices = map
        onDevicesChanged?(snapshot.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }

    private func handleSessionStarted(_ session: GCKCastSession) {
        let device = CastDevice(
            id: session.device.deviceID,
            name: session.device.friendlyName ?? "Chromecast",
            modelName: session.device.modelName
        )
        let backend = ChromecastPlaybackBackend(session: session) { [weak self] in
            self?.metadataProvider?()
        }
        onVolumeChanged?(Double(session.currentDeviceVolume))
        onSessionConnected?(device, backend)
    }

    private func handleSessionEnded(_ error: Error?) {
        onSessionDisconnected?(error == nil ? nil : "Couldn't stay connected to Chromecast.")
    }
}

extension GoogleCastDriver: @preconcurrency GCKDiscoveryManagerListener {
    func didUpdateDeviceList() {
        refreshDevices()
    }
}

extension GoogleCastDriver: @preconcurrency GCKSessionManagerListener {
    func sessionManager(_ sessionManager: GCKSessionManager, didStart session: GCKCastSession) {
        handleSessionStarted(session)
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didResumeCastSession session: GCKCastSession) {
        handleSessionStarted(session)
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didFailToStart session: GCKCastSession, withError error: Error) {
        handleSessionEnded(error)
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didEnd session: GCKCastSession, withError error: Error?) {
        handleSessionEnded(error)
    }

    func sessionManager(_ sessionManager: GCKSessionManager, didSuspend session: GCKCastSession, with reason: GCKConnectionSuspendReason) {
        handleSessionEnded(nil)
    }

    func sessionManager(_ sessionManager: GCKSessionManager, castSession: GCKCastSession, didReceiveDeviceVolume volume: Float, muted: Bool) {
        onVolumeChanged?(Double(volume))
    }
}

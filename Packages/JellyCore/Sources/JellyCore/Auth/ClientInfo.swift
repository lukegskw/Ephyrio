import Foundation

/// Identifies this app install to the Jellyfin server (the `Authorization: MediaBrowser ...` header).
public struct ClientInfo: Sendable, Equatable {
    public let clientName: String
    public let deviceName: String
    public let deviceId: String
    public let version: String

    public init(clientName: String = "JellyBeat", deviceName: String, deviceId: String, version: String) {
        self.clientName = clientName
        self.deviceName = deviceName
        self.deviceId = deviceId
        self.version = version
    }

    /// `MediaBrowser Client="…", Device="…", DeviceId="…", Version="…"[, Token="…"]`
    ///
    /// Quotes and control characters are stripped from values so they cannot break the header.
    public func authorizationHeader(token: String? = nil) -> String {
        var fields = [
            ("Client", clientName), ("Device", deviceName), ("DeviceId", deviceId), ("Version", version),
        ]
        if let token { fields.append(("Token", token)) }
        let rendered = fields.map { "\($0.0)=\"\(Self.sanitized($0.1))\"" }.joined(separator: ", ")
        return "MediaBrowser " + rendered
    }

    private static func sanitized(_ value: String) -> String {
        String(value.unicodeScalars.filter { $0 != "\"" && !CharacterSet.controlCharacters.contains($0) })
    }
}

/// A stable per-install device id, persisted in the secret store and kept across sign-outs.
public enum DeviceIdentity {
    static let storageKey = "deviceId"

    public static func deviceId(in store: SecretStore) throws -> String {
        if let data = try store.data(for: storageKey), let id = String(data: data, encoding: .utf8), !id.isEmpty {
            return id
        }
        let id = UUID().uuidString.lowercased()
        try store.set(Data(id.utf8), for: storageKey)
        return id
    }

    /// Hardware model identifier (for example `iPhone17,1` or `Mac15,6`); the simulator reports its simulated model.
    public static var modelIdentifier: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        #if os(macOS)
        let name = "hw.model"
        #else
        let name = "hw.machine"
        #endif
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "Unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return "Unknown" }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Builds the `ClientInfo` for this install. Apps may pass a friendlier `deviceName`.
    public static func clientInfo(store: SecretStore, deviceName: String? = nil, version: String? = nil) throws -> ClientInfo {
        let appVersion = version
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0.0.0"
        return ClientInfo(deviceName: deviceName ?? modelIdentifier, deviceId: try deviceId(in: store), version: appVersion)
    }
}

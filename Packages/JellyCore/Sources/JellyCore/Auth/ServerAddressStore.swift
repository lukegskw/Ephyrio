import Foundation

/// Remembers the last server that answered, so the address does not have to be typed again (painful on tvOS).
/// Only the address is kept: it is not a secret. The access token lives in the Keychain (`SecretStore`).
public protocol ServerAddressStore: Sendable {
    func lastServerAddress() -> String?
    func saveLastServerAddress(_ address: String)
}

/// `@unchecked Sendable`: `UserDefaults` is documented as thread-safe but not annotated `Sendable` in the SDK.
public struct UserDefaultsServerAddressStore: ServerAddressStore, @unchecked Sendable {
    private static let key = "lastServerAddress"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func lastServerAddress() -> String? {
        guard let value = defaults.string(forKey: Self.key), !value.isEmpty else { return nil }
        return value
    }

    public func saveLastServerAddress(_ address: String) {
        defaults.set(address, forKey: Self.key)
    }
}

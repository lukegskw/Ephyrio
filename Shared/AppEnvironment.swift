import Foundation
import JellyCore

/// Process-wide services, shared by the phone/TV UI, CarPlay and remote commands (CLAUDE.md: one instance per process).
/// `PlayerEngine` joins here in P2.2.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let auth: AuthService

    private init() {
        let store = KeychainSecretStore()
        // If the Keychain cannot supply a persisted device id, fall back to a temporary one so the app still runs.
        let client = (try? DeviceIdentity.clientInfo(store: store))
            ?? ClientInfo(deviceName: DeviceIdentity.modelIdentifier, deviceId: UUID().uuidString.lowercased(), version: "0.0.0")
        auth = AuthService(store: store, client: client)
    }
}

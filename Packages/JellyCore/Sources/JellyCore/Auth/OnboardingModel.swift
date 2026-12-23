import Foundation
import Observation

public enum OnboardingError: Error, Equatable, Sendable {
    case invalidAddress
    case serverUnreachable
    case notJellyfin
    case serverError(Int)
    case missingUsername
    case wrongCredentials
    case quickConnectDisabled
    case quickConnectExpired
    case unexpectedResponse
    case storageFailed
    case unknown

    /// English text for the UI. Move to a string catalog with the rest of the copy (P6.5).
    public var message: String {
        switch self {
        case .invalidAddress: "That doesn't look like a server address. Try something like jellyfin.example.com or 192.168.1.10:8096."
        case .serverUnreachable: "Couldn't reach the server. Check the address and your connection."
        case .notJellyfin: "A server answered, but it doesn't look like Jellyfin."
        case .serverError(let status): "The server answered with an error (\(status))."
        case .missingUsername: "Enter your username."
        case .wrongCredentials: "Wrong username or password."
        case .quickConnectDisabled: "Quick Connect is turned off on this server."
        case .quickConnectExpired: "The code expired or wasn't approved. Try again."
        case .unexpectedResponse: "The server sent an answer Ephyrio couldn't understand."
        case .storageFailed: "Couldn't save your login securely on this device."
        case .unknown: "Something went wrong. Try again."
        }
    }
}

public enum QuickConnectState: Equatable, Sendable {
    case idle
    case starting
    /// Show `code` to the user; they approve it from a signed-in Jellyfin client.
    case waiting(code: String)
}

/// Drives the onboarding flow: server address, then password or Quick Connect login.
/// UI-free on purpose (lives in JellyCore) so it is unit-tested; the SwiftUI views only bind to it.
/// Success is reported by `AuthService.session` becoming non-nil.
@MainActor @Observable
public final class OnboardingModel {
    public var serverAddress = ""
    public var username = ""
    public var password = ""

    /// Set once a Jellyfin server answered at `serverAddress`; moves the flow to the login step.
    public private(set) var server: DiscoveredServer?
    public private(set) var quickConnectAvailable = false
    public private(set) var quickConnect: QuickConnectState = .idle
    public private(set) var isBusy = false
    public private(set) var error: OnboardingError?

    @ObservationIgnored private let auth: AuthService
    @ObservationIgnored private let addressStore: ServerAddressStore
    @ObservationIgnored private let discovery: ServerDiscovery
    @ObservationIgnored private let pollInterval: Duration
    @ObservationIgnored private let activateOnSignIn: Bool
    @ObservationIgnored private let onAuthenticated: (@MainActor (UserSession) -> Void)?
    @ObservationIgnored private var quickConnectTask: Task<Void, Never>?

    /// `addressStore` has no default on purpose: tests must pass an in-memory one so they never touch real defaults.
    /// The address field starts with the last server that worked, if any.
    public init(
        auth: AuthService,
        addressStore: ServerAddressStore,
        discovery: ServerDiscovery = ServerDiscovery(),
        quickConnectPollInterval: Duration = .seconds(3),
        activateOnSignIn: Bool = true,
        onAuthenticated: (@MainActor (UserSession) -> Void)? = nil
    ) {
        self.auth = auth
        self.addressStore = addressStore
        self.discovery = discovery
        self.pollInterval = quickConnectPollInterval
        self.activateOnSignIn = activateOnSignIn
        self.onAuthenticated = onAuthenticated
        self.serverAddress = addressStore.lastServerAddress() ?? ""
    }

    // MARK: Server step

    public func connect() async {
        guard !isBusy else { return }
        let address = serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { error = .invalidAddress; return }

        isBusy = true
        error = nil
        defer { isBusy = false }
        do {
            let found = try await discovery.discover(address)
            quickConnectAvailable = (try? await auth.isQuickConnectEnabled(on: found.url)) ?? false
            addressStore.saveLastServerAddress(found.url.absoluteString)   // the normalized address that worked
            server = found
        } catch is CancellationError {
            return
        } catch {
            self.error = Self.map(error)
        }
    }

    /// Back to the server step (wrong server, typo...). Also stops any Quick Connect in progress.
    public func changeServer() {
        cancelQuickConnect()
        server = nil
        quickConnectAvailable = false
        password = ""
        error = nil
    }

    // MARK: Password login

    public func signInWithPassword() async {
        guard let server, !isBusy else { return }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { error = .missingUsername; return }

        cancelQuickConnect()
        isBusy = true
        error = nil
        defer { isBusy = false }
        do {
            // An empty password is valid on Jellyfin (accounts without one), so it is not rejected here.
            let session = try await auth.signIn(to: server.url, username: name, password: password, activate: activateOnSignIn)
            password = ""
            onAuthenticated?(session)
        } catch is CancellationError {
            return
        } catch {
            self.error = Self.map(error)
        }
    }

    // MARK: Quick Connect

    /// Asks the server for a code and waits for approval in the background. Observe `quickConnect`.
    public func startQuickConnect() {
        guard let server else { return }
        cancelQuickConnect()
        error = nil
        quickConnect = .starting
        quickConnectTask = Task { [auth, pollInterval] in
            do {
                let challenge = try await auth.startQuickConnect(on: server.url)
                quickConnect = .waiting(code: challenge.code)
                let session = try await auth.completeQuickConnect(challenge, pollInterval: pollInterval, activate: self.activateOnSignIn)
                quickConnect = .idle
                self.onAuthenticated?(session)
            } catch is CancellationError {
                // cancelQuickConnect() already reset the state
            } catch {
                quickConnect = .idle
                self.error = Self.map(error)
            }
        }
    }

    public func cancelQuickConnect() {
        quickConnectTask?.cancel()
        quickConnectTask = nil
        quickConnect = .idle
    }

    // MARK: Errors

    static func map(_ error: Error) -> OnboardingError {
        switch error {
        case let error as ServerDiscoveryError:
            switch error {
            case .invalidURL: .invalidAddress
            case .unreachable: .serverUnreachable
            case .httpStatus(let status): .serverError(status)
            case .notJellyfin: .notJellyfin
            }
        case let error as AuthError:
            switch error {
            case .invalidCredentials: .wrongCredentials
            case .unreachable: .serverUnreachable
            case .httpStatus(let status): .serverError(status)
            case .invalidResponse: .unexpectedResponse
            case .storageFailed: .storageFailed
            case .quickConnectDisabled: .quickConnectDisabled
            case .quickConnectExpired: .quickConnectExpired
            }
        default:
            .unknown
        }
    }
}

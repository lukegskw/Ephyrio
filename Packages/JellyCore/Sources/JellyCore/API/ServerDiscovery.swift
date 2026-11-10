import Foundation

/// Public information a Jellyfin server returns from `GET /System/Info/Public`.
public struct ServerInfo: Sendable, Equatable, Codable {
    public let serverName: String
    public let version: String
    public let id: String
    public let localAddress: String?
    public let productName: String?
    public let operatingSystem: String?
    public let startupWizardCompleted: Bool?

    enum CodingKeys: String, CodingKey {
        case serverName = "ServerName"
        case version = "Version"
        case id = "Id"
        case localAddress = "LocalAddress"
        case productName = "ProductName"
        case operatingSystem = "OperatingSystem"
        case startupWizardCompleted = "StartupWizardCompleted"
    }
}

/// A server that answered the public-info probe, with the normalized base URL that worked.
public struct DiscoveredServer: Sendable, Equatable {
    public let url: URL
    public let info: ServerInfo
}

public enum ServerDiscoveryError: Error, Sendable, Equatable {
    /// The input is empty, malformed, or not an http(s) address.
    case invalidURL
    /// Nothing answered (DNS failure, refused, timeout, TLS failure...).
    case unreachable(URLError.Code)
    /// The server answered with a non-2xx status.
    case httpStatus(Int)
    /// A 2xx answer that is not a Jellyfin public-info document.
    case notJellyfin
}

/// Validates a user-typed server address and checks that a Jellyfin server answers there.
public struct ServerDiscovery: Sendable {
    static let publicInfoPath = "System/Info/Public"

    private let session: URLSession
    private let timeout: TimeInterval

    public init(session: URLSession = .shared, timeout: TimeInterval = 10) {
        self.session = session
        self.timeout = timeout
    }

    /// Turns what the user typed into base URLs to try, most preferred first.
    ///
    /// - With no scheme, `https` is tried before `http`.
    /// - Scheme and host are lowercased; credentials, query, fragment and trailing slashes are dropped.
    /// - A path is kept, because Jellyfin is often served from a sub-path behind a reverse proxy.
    public static func candidateURLs(for input: String) throws -> [URL] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ServerDiscoveryError.invalidURL }

        let raws = trimmed.contains("://") ? [trimmed] : ["https://" + trimmed, "http://" + trimmed]
        return try raws.map { raw in
            guard var components = URLComponents(string: raw),
                  let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  let host = components.host, !host.isEmpty
            else { throw ServerDiscoveryError.invalidURL }

            components.scheme = scheme
            components.host = host.lowercased()
            components.user = nil
            components.password = nil
            components.query = nil
            components.fragment = nil
            var path = components.path
            while path.hasSuffix("/") { path.removeLast() }
            components.path = path

            guard let url = components.url else { throw ServerDiscoveryError.invalidURL }
            return url
        }
    }

    /// Finds a Jellyfin server at the address the user typed.
    ///
    /// If several candidates fail, the error from a server that *answered* (wrong status, not Jellyfin)
    /// wins over "unreachable", because it tells the user more.
    public func discover(_ input: String) async throws -> DiscoveredServer {
        let candidates = try Self.candidateURLs(for: input)
        var errors: [ServerDiscoveryError] = []
        for base in candidates {
            do {
                return try await probe(base)
            } catch let error as ServerDiscoveryError {
                errors.append(error)
            }
        }
        let answered = errors.first { if case .unreachable = $0 { false } else { true } }
        throw answered ?? errors.first ?? ServerDiscoveryError.invalidURL
    }

    private func probe(_ base: URL) async throws -> DiscoveredServer {
        var request = URLRequest(url: base.appendingPathComponent(Self.publicInfoPath))
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw ServerDiscoveryError.unreachable(error.code)
        }

        guard let http = response as? HTTPURLResponse else { throw ServerDiscoveryError.notJellyfin }
        guard (200..<300).contains(http.statusCode) else { throw ServerDiscoveryError.httpStatus(http.statusCode) }
        guard let info = try? JSONDecoder().decode(ServerInfo.self, from: data) else {
            throw ServerDiscoveryError.notJellyfin
        }
        return DiscoveredServer(url: base, info: info)
    }
}

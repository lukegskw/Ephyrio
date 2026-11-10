import Foundation

/// Downloads item artwork as raw image bytes, authenticating with the `Authorization` header.
/// Failures are not errors the user cares about (the screen simply has no cover), so they give `nil`.
public struct ArtworkLoader: Sendable {
    private let session: UserSession
    private let client: ClientInfo
    private let urlSession: URLSession

    public init(session: UserSession, client: ClientInfo, urlSession: URLSession = .shared) {
        self.session = session
        self.client = client
        self.urlSession = urlSession
    }

    public func data(for image: ImageRef, width: Int = 600) async -> Data? {
        guard let url = ImageURLBuilder(serverURL: session.serverURL).url(for: image, width: width) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue(client.authorizationHeader(token: session.accessToken), forHTTPHeaderField: "Authorization")

        guard let (data, response) = try? await urlSession.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty
        else { return nil }
        // A proxy or login page answering with HTML must not be mistaken for a cover.
        if let type = http.value(forHTTPHeaderField: "Content-Type"), !type.lowercased().hasPrefix("image/") { return nil }
        return data
    }
}

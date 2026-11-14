import Foundation

/// Sends requests to the signed-in server with the `Authorization` header and turns failures into `LibraryError`.
/// Shared by the library reads and the playback reports so the error handling is written once.
struct AuthenticatedRequester: Sendable {
    let session: UserSession
    let client: ClientInfo
    let urlSession: URLSession
    /// Told when the server rejects this session's token (HTTP 401), once per rejected request. The app signs out.
    var retry: RetryPolicy = .standard
    var onUnauthorized: (@Sendable (UserSession) -> Void)?

    /// `path` is relative to the server URL (a server under a sub-path keeps it); `query` values are percent-encoded.
    func url(path: String, query: [(String, String)] = []) -> URL? {
        guard var components = URLComponents(url: session.serverURL, resolvingAgainstBaseURL: false) else { return nil }
        var basePath = components.percentEncodedPath
        while basePath.hasSuffix("/") { basePath.removeLast() }
        components.percentEncodedPath = basePath + path
        if !query.isEmpty {
            components.percentEncodedQuery = query.map { "\($0.0)=\(URLEncoding.component($0.1))" }.joined(separator: "&")
        }
        return components.url
    }

    func request(url: URL, method: String, body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(client.authorizationHeader(token: session.accessToken), forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    @discardableResult
    func send(_ request: URLRequest) async throws -> Data {
        var failures = 0
        while true {
            try Task.checkCancellation()
            let failure: any Error
            var retryAfter: String?
            do {
                let (data, response) = try await urlSession.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw LibraryError.invalidResponse }
                if (200..<300).contains(http.statusCode) { return data }
                if http.statusCode == 401 { onUnauthorized?(session); throw LibraryError.unauthorized }
                retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                failure = LibraryError.httpStatus(http.statusCode)
            } catch let error as URLError where error.code == .cancelled { throw CancellationError() }
            catch let error as URLError { failure = LibraryError.unreachable(error.code) }
            catch { failure = error }
            guard ["GET", "HEAD"].contains(request.httpMethod ?? "GET"),
                  try await retry.pause(afterFailure: failures, error: failure, retryAfter: retryAfter) else { throw failure }
            failures += 1
        }
    }
}

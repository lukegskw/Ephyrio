import Foundation

/// URLProtocol stub keyed by host, so tests running in parallel never share a handler.
/// Give every test its own host (for example `a.test`).
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

    static func register(host: String, handler: @escaping Handler) {
        lock.lock(); defer { lock.unlock() }
        handlers[host] = handler
    }

    private static func handler(for host: String) -> Handler? {
        lock.lock(); defer { lock.unlock() }
        return handlers[host]
    }

    /// A session whose requests all go to the registered handlers.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let host = request.url?.host, let handler = Self.handler(for: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

/// Thread-safe list of the URLs a handler saw.
final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [URL] = []
    func record(_ url: URL?) { lock.lock(); defer { lock.unlock() }; if let url { urls.append(url) } }
    var recorded: [URL] { lock.lock(); defer { lock.unlock() }; return urls }
}

func httpResponse(_ url: URL?, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(url: url ?? URL(string: "https://invalid.test")!, statusCode: status, httpVersion: nil, headerFields: nil)!
}

/// URLSession hands POST bodies to a URLProtocol as a stream; read it back for assertions.
func bodyData(of request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open(); defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 1024)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

/// Records full requests (URL, method, headers, body) seen by a handler.
final class FullRequestRecorder: @unchecked Sendable {
    struct Entry: Sendable { let url: URL?; let method: String?; let headers: [String: String]; let body: Data }
    private let lock = NSLock()
    private var entries: [Entry] = []
    func record(_ request: URLRequest) {
        lock.lock(); defer { lock.unlock() }
        entries.append(Entry(url: request.url, method: request.httpMethod,
                             headers: request.allHTTPHeaderFields ?? [:], body: bodyData(of: request)))
    }
    var recorded: [Entry] { lock.lock(); defer { lock.unlock() }; return entries }
}

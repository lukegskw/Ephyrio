import Foundation

/// Coalesce delegate progress before it reaches the main actor; completion and failure are never delayed.
struct DownloadProgressThrottle {
    private var last: [UUID: TimeInterval] = [:]
    mutating func accepts(_ attempt: UUID, at time: TimeInterval) -> Bool {
        if let previous = last[attempt], time - previous < 0.2 { return false }
        last[attempt] = time; return true
    }
    mutating func finish(_ attempt: UUID) { last[attempt] = nil }
}

/// URLSession delegates are nonisolated. Move temporary files before returning from the delegate callback.
public final class BackgroundDownloadTransport: NSObject, DownloadTransport, URLSessionDownloadDelegate, @unchecked Sendable {
    public static let identifier = "com.gigliodev.jellybeat.audio-downloads.v1"
    private let lock = NSLock()
    private var callback: (@Sendable (DownloadEvent) -> Void)?
    private var progress = DownloadProgressThrottle()
    private let incoming: URL
    private var sessionStorage: URLSession!

    public init(incoming: URL, background: Bool = true) {
        self.incoming = incoming
        super.init()
        let config: URLSessionConfiguration
        #if os(iOS)
        config = background ? .background(withIdentifier: Self.identifier) : .default
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        #else
        config = .default
        #endif
        config.httpMaximumConnectionsPerHost = 3
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 7 * 24 * 60 * 60
        sessionStorage = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }
    public func setEvents(_ callback: @escaping @Sendable (DownloadEvent) -> Void) { lock.withLock { self.callback = callback } }
    private func emit(_ event: DownloadEvent) { lock.withLock { callback }?(event) }
    public func start(_ request: URLRequest, attempt: UUID) {
        let task = sessionStorage.downloadTask(with: request)
        task.taskDescription = attempt.uuidString
        task.resume()
    }
    public func resume(_ attempt: UUID) {
        sessionStorage.getAllTasks { @Sendable tasks in
            tasks.filter { $0.taskDescription == attempt.uuidString && $0.state == .suspended }.forEach { $0.resume() }
        }
    }
    public func cancel(_ attempt: UUID) {
        sessionStorage.getAllTasks { @Sendable tasks in
            tasks.filter { $0.taskDescription == attempt.uuidString }.forEach { $0.cancel() }
        }
    }
    public func tasks() async -> [DownloadTaskInfo] {
        let tasks = await sessionStorage.allTasks
        return tasks.compactMap { task in
            guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { task.cancel(); return nil }
            return DownloadTaskInfo(attempt: id)
        }
    }
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                           totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        guard lock.withLock({ progress.accepts(id, at: ProcessInfo.processInfo.systemUptime) }) else { return }
        emit(.progress(id, received: totalBytesWritten, expected: totalBytesExpectedToWrite))
    }
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        lock.withLock { progress.finish(id) }
        let response = downloadTask.response as? HTTPURLResponse
        let mime = response?.mimeType?.lowercased() ?? ""
        guard let response, (200..<300).contains(response.statusCode), !mime.contains("json"), !mime.contains("html"), !mime.contains("mpegurl"),
              let bytes = try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes > 0 else {
            emit(.failed(id, unauthorized: response?.statusCode == 401, retryable: response.map { [408, 429, 500, 502, 503, 504].contains($0.statusCode) } ?? false, retryAfter: response?.value(forHTTPHeaderField: "Retry-After"))); return
        }
        do {
            try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
            var directory = incoming; var values = URLResourceValues(); values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            let staged = incoming.appendingPathComponent(id.uuidString + "_" + UUID().uuidString)
            // URLSession owns transfer framing/range resumption; Content-Length may describe only the final range.
            try FileManager.default.moveItem(at: location, to: staged)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: staged.path)
            #endif
            emit(.staged(id, staged, bytes: Int64(bytes)))
        } catch { emit(.failed(id, unauthorized: false)) }
    }
    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        lock.withLock { progress.finish(id) }
        guard error != nil else { return }
        emit(.failed(id, unauthorized: (task.response as? HTTPURLResponse)?.statusCode == 401, retryable: error.map(RetryPolicy.isTransient) ?? false))
    }
    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) { emit(.finishedBackgroundEvents) }
}

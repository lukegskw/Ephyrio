#if DEBUG
import Foundation
import JellyCore

/// Deterministic silent transfer fixture. Never creates a URLSession or accesses a real server.
final class PreviewDownloadTransport: DownloadTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var event: (@Sendable (DownloadEvent) -> Void)?
    private let finishes: Bool
    init(finishes: Bool = false) { self.finishes = finishes }
    func setEvents(_ callback: @escaping @Sendable (DownloadEvent) -> Void) { lock.withLock { event = callback } }
    func start(_ request: URLRequest, attempt: UUID) {
        let callback = lock.withLock { event }
        callback?(.progress(attempt, received: 25, expected: 100))
        guard finishes else { return }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            if let id = request.url?.pathComponents.dropFirst(2).first, let source = StoreCaptureMode.audio(id) {
                try FileManager.default.copyItem(at: source, to: file)
                let size = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
                callback?(.staged(attempt, file, bytes: size))
            } else {
                try Data([1, 2, 3]).write(to: file)
                callback?(.staged(attempt, file, bytes: 3))
            }
        }
        catch { callback?(.failed(attempt, unauthorized: false)) }
    }
    func cancel(_ attempt: UUID) {}
    func resume(_ attempt: UUID) {}
    func tasks() async -> [DownloadTaskInfo] { [] }
}
#endif

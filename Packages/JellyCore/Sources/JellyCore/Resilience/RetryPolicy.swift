import Foundation

/// Bounded retries for transient failures. Callers decide whether an operation is safe to repeat.
public struct RetryPolicy: Sendable {
    public let delays: [Duration]
    private let sleep: @Sendable (Duration) async throws -> Void
    public init(delays: [Duration] = [.milliseconds(300), .seconds(1)],
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.delays = delays; self.sleep = sleep
    }
    public static let standard = RetryPolicy()
    public static let none = RetryPolicy(delays: [])
    public static func isTransient(_ error: any Error) -> Bool {
        if error is CancellationError { return false }
        if let error = error as? LibraryError {
            switch error {
            case .httpStatus(let code): return [408, 429, 500, 502, 503, 504].contains(code)
            case .unreachable(let code): return transient(code)
            default: return false
            }
        }
        if let error = error as? URLError { return transient(error.code) }
        return false
    }
    private static func transient(_ code: URLError.Code) -> Bool {
        [.timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost, .notConnectedToInternet].contains(code)
    }
    public func pause(afterFailure attempt: Int, error: any Error, retryAfter: String? = nil) async throws -> Bool {
        try Task.checkCancellation()
        guard delays.indices.contains(attempt), Self.isTransient(error) else { return false }
        var delay = delays[attempt]
        if let retryAfter, let seconds = Self.retryAfterSeconds(retryAfter) {
            // Do not retry before the server allows it. Long cooldowns require an explicit later retry.
            guard seconds <= 5 else { return false }
            delay = max(delay, .seconds(max(0, seconds)))
        }
        try await sleep(delay); try Task.checkCancellation(); return true
    }
    static func retryAfterSeconds(_ value: String) -> Double? {
        if let number = Double(value), number.isFinite { return max(0, number) }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value).map { max(0, $0.timeIntervalSinceNow) }
    }
    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        var failures = 0
        while true {
            try Task.checkCancellation()
            do { return try await operation() }
            catch {
                guard try await pause(afterFailure: failures, error: error) else { throw error }
                failures += 1
            }
        }
    }
}

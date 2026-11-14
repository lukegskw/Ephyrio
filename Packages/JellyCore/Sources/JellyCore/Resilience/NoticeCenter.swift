import Foundation
import Observation

public enum UserFacingError {
    /// Never expose a raw NSError description: it may contain a credential-bearing stream URL.
    public static func message(_ error: any Error) -> String {
        if let error = error as? LibraryError {
            switch error {
            case .unauthorized: return "Your sign-in expired. Sign in again."
            case .unreachable: return "Couldn't connect to your server. Check your connection and try again."
            case .httpStatus(429): return "Your server is busy. Try again shortly."
            case .httpStatus: return "Your server couldn't complete this request. Try again."
            case .invalidResponse: return "Your server returned an unreadable response. Try again."
            }
        }
        if error is PlayerError { return "Couldn't play this track. Try another track or check your connection." }
        return "Couldn't complete this action. Please try again."
    }
}
public struct AppNotice: Identifiable, Equatable, Sendable {
    public let id: String
    public let message: String
    public let canRetry: Bool
}
@MainActor @Observable public final class NoticeCenter {
    public private(set) var notice: AppNotice?
    @ObservationIgnored private var retryAction: (@MainActor () async -> Void)?
    public init() {}
    public func show(id: String, message: String, retry: (@MainActor () async -> Void)? = nil) {
        retryAction = retry; notice = AppNotice(id: id, message: message, canRetry: retry != nil)
    }
    public func report(_ error: any Error, id: String, retry: (@MainActor () async -> Void)? = nil) {
        guard !(error is CancellationError) else { return }
        show(id: id, message: UserFacingError.message(error), retry: retry)
    }
    public func dismiss() { notice = nil; retryAction = nil }
    public func retry() async { let action = retryAction; dismiss(); await action?() }
}

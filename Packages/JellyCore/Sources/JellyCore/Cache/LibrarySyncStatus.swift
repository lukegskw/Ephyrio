import Foundation
import Observation

@MainActor @Observable public final class LibrarySyncStatus {
    public var isSyncing = false
    public var lastSynced: Date?
    public var error: String?
    public init() {}
}

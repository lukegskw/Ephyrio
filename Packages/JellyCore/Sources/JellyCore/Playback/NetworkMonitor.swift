import Foundation
import Network
import Observation

/// Tells whether the device is on an unmetered link (`.wifi`) or an expensive one (`.cellular`), so streaming can use
/// the matching quality. "Expensive" also covers a phone hotspot, which is what we want for saving data.
@MainActor @Observable
public final class NetworkMonitor {
    public private(set) var kind: NetworkKind = .wifi

    @ObservationIgnored private let monitor = NWPathMonitor()

    public init() {
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let newKind = Self.kind(isExpensive: path.isExpensive, usesCellular: path.usesInterfaceType(.cellular))
            Task { @MainActor in self?.kind = newKind }
        }
        monitor.start(queue: DispatchQueue(label: "JellyCore.NetworkMonitor", qos: .utility))
    }

    nonisolated static func kind(isExpensive: Bool, usesCellular: Bool) -> NetworkKind {
        isExpensive || usesCellular ? .cellular : .wifi
    }
}

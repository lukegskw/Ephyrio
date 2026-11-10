import JellyfinAPI

/// Single place where the Jellyfin SDK is re-exported to the rest of JellyCore.
/// App targets never import `JellyfinAPI` directly: they go through JellyCore models (P1.6).
enum JellyfinSDK {
    /// Compile-time proof that the SDK links on every platform (P1.2).
    typealias Client = JellyfinClient
}

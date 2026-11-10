import Foundation

/// A reference to another library item by id, with its display name (an artist or album of a track).
public struct EntityRef: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
}

/// Which image to show for an item. Build the URL with the server address later (`/Items/{itemID}/Images/Primary`);
/// `tag` busts caches when the artwork changes, `blurHash` is a tiny placeholder shown while it loads.
public struct ImageRef: Codable, Hashable, Sendable {
    public let itemID: String
    public let tag: String?
    public let blurHash: String?
}

/// Display strings used when the server has no value. Kept in one place so they can be localized later (P6.5).
enum Fallback {
    static let unknownArtist = "Unknown Artist"
}

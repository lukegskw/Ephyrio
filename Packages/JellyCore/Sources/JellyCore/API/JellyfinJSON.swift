import Foundation

/// JSON decoding for Jellyfin responses. The SDK's own date strategy is internal, and Jellyfin sends dates with 7
/// fractional digits (`2024-03-02T18:21:44.0000000Z`), which the default decoder rejects, so fractions are dropped
/// before parsing (sub-second precision is not used anywhere in the app).
enum JellyfinJSON {
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            let whole = raw.replacing(/\.\d+/, with: "")
            guard let date = try? Date(whole, strategy: .iso8601) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
            }
            return date
        }
        return decoder
    }
}

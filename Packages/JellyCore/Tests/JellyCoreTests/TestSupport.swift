import Foundation

/// Decodes Jellyfin JSON the way the SDK client does. The SDK's own date strategy is internal, and Jellyfin sends
/// 7 fractional digits, so fractions are dropped before parsing (precision is irrelevant to these tests).
func jellyfinDecoder() -> JSONDecoder {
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

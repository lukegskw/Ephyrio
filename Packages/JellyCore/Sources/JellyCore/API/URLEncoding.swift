import Foundation

enum URLEncoding {
    /// Percent-encodes everything except unreserved characters (and `keeping`). Stricter than `URLQueryItem`, which
    /// leaves `+` and `&` alone, and safe for path segments because `/` is encoded too.
    static func component(_ value: String, keeping extra: String = "") -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~" + extra)
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

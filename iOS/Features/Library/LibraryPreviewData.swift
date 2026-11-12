#if DEBUG
import Foundation
import JellyCore

/// A silent, deterministic library for previews and UI tests: it never touches the network. With `--large-library` it
/// is big enough to prove that scrolling and the A to Z jump stay smooth (12 000 songs); otherwise it is small.
/// Names are spread over the alphabet like a real collection, so a jump to "M" has to land on an "M".
enum LibraryPreviewData {
    static var isLarge: Bool { ProcessInfo.processInfo.arguments.contains("--large-library") }

    @MainActor
    static func model() -> LibraryModel {
        let large = isLarge
        // `--slow-library`: every answer takes a moment, like a real server (the instant fixture hid scrolling bugs).
        let delay: UInt64 = ProcessInfo.processInfo.arguments.contains("--slow-library") ? 250_000_000 : 0
        let model = LibraryModel(
            loadPage: { content, start, limit in
                if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                let total = Self.total(for: content, large: large)
                let end = min(start + limit, total)
                let rows: [LibraryEntry?] = start < end ? (start..<end).map { Self.item(content, position: $0, total: total) } : []
                return LibraryPage(items: rows, startIndex: start, totalCount: total)
            },
            loadOffset: { content, letter in
                if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                let total = Self.total(for: content, large: large)
                return Self.offset(of: letter, total: total)
            })
        // `--library-segment tracks` opens a given segment (for screenshots and UI tests).
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "--library-segment"), arguments.indices.contains(index + 1),
           let segment = LibraryModel.Segment(rawValue: arguments[index + 1]) {
            model.segment = segment
        }
        return model
    }

    static func total(for content: LibraryContent, large: Bool) -> Int {
        if content.genreID != nil { return 40 }
        if content.favoritesOnly {
            switch content.kind { case .tracks: return 40; case .albums: return 15; default: return 9 }
        }
        switch content.kind {
        case .tracks: return large ? 12_000 : 300
        case .albums: return large ? 3_000 : 120
        case .artists: return large ? 1_200 : 60
        case .playlists: return 8
        case .genres: return 12
        }
    }

    /// Rows before the first letter: digits and symbols, which the index calls "#".
    private static func symbolRows(_ total: Int) -> Int { total / 50 }

    static func offset(of letter: Character, total: Int) -> Int {
        guard letter != "#", let slot = LibraryIndex.letters.firstIndex(of: letter) else { return 0 }
        let symbols = symbolRows(total)
        let letterSlot = slot - 1                      // "A" is 0
        let remaining = total - symbols
        return symbols + (letterSlot * remaining + 25) / 26     // first position whose letter is at or after this one
    }

    /// The name at a position of the name-ordered list.
    static func name(at position: Int, total: Int, noun: String) -> String {
        let symbols = symbolRows(total)
        if position < symbols { return "\(position % 10) \(noun) \(position)" }
        let letter = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")[min((position - symbols) * 26 / max(total - symbols, 1), 25)]
        return "\(letter) \(noun) \(position)"
    }

    static func item(_ content: LibraryContent, position: Int, total: Int) -> LibraryEntry? {
        // Any other order than A to Z simply runs the same rows the other way, so a test can see the order changed.
        let reversed = content.sort.descending || content.sort.field != .name
        let p = reversed ? total - 1 - position : position
        let cover = ImageRef(itemID: "preview-\(p % 7)")
        switch content.kind {
        case .tracks:
            return .track(Track(id: "t\(p)", title: name(at: p, total: total, noun: "Song"), artistName: "Artist \(p % 40)",
                                artists: [EntityRef(id: "ar\(p % 40)", name: "Artist \(p % 40)")],
                                album: EntityRef(id: "al\(p % 40)-", name: "Album \(p % 40)"),
                                duration: TimeInterval(150 + p % 120), isFavorite: content.favoritesOnly, image: cover))
        case .albums:
            return .album(Album(id: "al\(p)-\(content.genreID ?? "")", title: name(at: p, total: total, noun: "Album"),
                                artistName: "Artist \(p % 40)", artists: [EntityRef(id: "ar\(p % 40)", name: "Artist \(p % 40)")],
                                year: 1970 + p % 55, image: cover))
        case .artists:
            return .artist(Artist(id: "ar\(p)", name: name(at: p, total: total, noun: "Artist"), albumCount: 1 + p % 9, image: cover))
        case .playlists:
            return .playlist(Playlist(id: "pl\(p)", name: name(at: p, total: total, noun: "Playlist"), trackCount: 10 + p % 40))
        case .genres:
            return .genre(Genre(id: "g\(p)", name: ["Rock", "Jazz", "Folk", "Blues", "Metal", "Pop", "Soul", "Funk", "Punk", "Reggae",
                                                    "Techno", "Classical"][p % 12]))
        }
    }
}
#endif

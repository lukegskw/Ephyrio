import Foundation
import JellyfinAPI

// Maps SDK `BaseItemDto` values to JellyCore's own models. Each initializer returns nil when the item is not
// of the expected kind or lacks an id/name, so a mixed server response can be filtered with `compactMap`.

private let ticksPerSecond = 10_000_000.0

private extension Optional where Wrapped == String {
    /// The string, unless it is nil or empty.
    var nonEmpty: String? { self.flatMap { $0.isEmpty ? nil : $0 } }
}

private func seconds(fromTicks ticks: Int?) -> TimeInterval? {
    ticks.map { Double($0) / ticksPerSecond }
}

private func releaseYear(of dto: BaseItemDto) -> Int? {
    if let year = dto.productionYear { return year }
    guard let date = dto.premiereDate else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar.component(.year, from: date)
}

private func refs(_ pairs: [NameIDPair]?) -> [EntityRef] {
    (pairs ?? []).compactMap { pair in
        guard let id = pair.id.nonEmpty, let name = pair.name.nonEmpty else { return nil }
        return EntityRef(id: id, name: name)
    }
}

private func primaryImage(of dto: BaseItemDto) -> ImageRef? {
    guard let id = dto.id.nonEmpty, let tag = dto.imageTags?["Primary"] else { return nil }
    return ImageRef(itemID: id, tag: tag, blurHash: dto.imageBlurHashes?.primary?[tag])
}

extension Track {
    public init?(_ dto: BaseItemDto) {
        guard dto.type == .audio, let id = dto.id.nonEmpty, let title = dto.name.nonEmpty else { return nil }

        let artists = refs(dto.artistItems)
        let names = (dto.artists ?? []).filter { !$0.isEmpty }
        let displayNames = names.isEmpty ? artists.map(\.name) : names

        let album: EntityRef? = {
            guard let albumID = dto.albumID.nonEmpty, let name = dto.album.nonEmpty else { return nil }
            return EntityRef(id: albumID, name: name)
        }()
        let albumImage: ImageRef? = {
            guard let albumID = dto.albumID.nonEmpty, let tag = dto.albumPrimaryImageTag else { return nil }
            return ImageRef(itemID: albumID, tag: tag, blurHash: dto.imageBlurHashes?.primary?[tag])
        }()

        self.init(
            id: id,
            title: title,
            artistName: displayNames.isEmpty
                ? (dto.albumArtist.nonEmpty ?? Fallback.unknownArtist)
                : displayNames.joined(separator: ", "),
            artists: artists,
            albumArtistName: dto.albumArtist.nonEmpty,
            album: album,
            trackNumber: dto.indexNumber,
            discNumber: dto.parentIndexNumber,
            duration: seconds(fromTicks: dto.runTimeTicks) ?? 0,
            year: releaseYear(of: dto),
            genres: dto.genres ?? [],
            container: dto.container.nonEmpty,
            isFavorite: dto.userData?.isFavorite ?? false,
            playCount: dto.userData?.playCount ?? 0,
            image: primaryImage(of: dto) ?? albumImage,
            playlistItemID: dto.playlistItemID.nonEmpty,
            normalizationGain: dto.normalizationGain.map(Double.init),
            albumNormalizationGain: dto.albumNormalizationGain.map(Double.init)
        )
    }
}

extension Album {
    public init?(_ dto: BaseItemDto) {
        guard dto.type == .musicAlbum, let id = dto.id.nonEmpty, let title = dto.name.nonEmpty else { return nil }
        let artists = refs(dto.albumArtists)
        self.init(
            id: id,
            title: title,
            artistName: dto.albumArtist.nonEmpty
                ?? (artists.isEmpty ? Fallback.unknownArtist : artists.map(\.name).joined(separator: ", ")),
            artists: artists,
            year: releaseYear(of: dto),
            trackCount: dto.childCount ?? dto.songCount,
            duration: seconds(fromTicks: dto.runTimeTicks),
            genres: dto.genres ?? [],
            isFavorite: dto.userData?.isFavorite ?? false,
            image: primaryImage(of: dto)
        )
    }
}

extension Artist {
    public init?(_ dto: BaseItemDto) {
        guard dto.type == .musicArtist, let id = dto.id.nonEmpty, let name = dto.name.nonEmpty else { return nil }
        self.init(
            id: id,
            name: name,
            albumCount: dto.albumCount,
            trackCount: dto.songCount,
            genres: dto.genres ?? [],
            isFavorite: dto.userData?.isFavorite ?? false,
            image: primaryImage(of: dto)
        )
    }
}

extension Playlist {
    public init?(_ dto: BaseItemDto) {
        guard dto.type == .playlist, let id = dto.id.nonEmpty, let name = dto.name.nonEmpty else { return nil }
        self.init(
            id: id,
            name: name,
            trackCount: dto.childCount,
            duration: seconds(fromTicks: dto.runTimeTicks),
            isFavorite: dto.userData?.isFavorite ?? false,
            image: primaryImage(of: dto)
        )
    }
}

extension Genre {
    public init?(_ dto: BaseItemDto) {
        guard dto.type == .musicGenre || dto.type == .genre,
              let id = dto.id.nonEmpty, let name = dto.name.nonEmpty else { return nil }
        self.init(id: id, name: name, image: primaryImage(of: dto))
    }
}

extension TrackLyrics {
    public init?(_ dto: LyricDto) {
        let raw = (dto.lyrics ?? []).enumerated().map { index, line in
            let start: TimeInterval? = line.start.flatMap { $0 >= 0 ? Double($0) / ticksPerSecond : nil }
            return LyricsLine(id: index, startTime: start, text: line.text ?? "")
        }
        let mapped = TrackLyrics(lines: raw)
        guard !mapped.isEmpty else { return nil }
        self = mapped
    }
}

// MARK: - Lists

extension Sequence where Element == BaseItemDto {
    /// Items that are valid tracks; everything else in a mixed response is skipped.
    public var tracks: [Track] { compactMap(Track.init) }
    public var albums: [Album] { compactMap(Album.init) }
    public var artists: [Artist] { compactMap(Artist.init) }
    public var playlists: [Playlist] { compactMap(Playlist.init) }
    public var genres: [Genre] { compactMap(Genre.init) }
}

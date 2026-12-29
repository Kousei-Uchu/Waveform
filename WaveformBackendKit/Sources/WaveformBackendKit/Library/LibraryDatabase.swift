import Foundation
import SwiftData

@Model
final class StoredTrack {
    @Attribute(.unique) var id: UUID
    var position: Int
    var title: String
    var author: String
    var durationMS: Double?
    var packedAt: String
    var mode: String
    var paths: Data
    var source: Data
    var match: Data
    var audioMedia: Data?
    var videoMedia: Data?
    var albumKey: String
    var artistKey: String
    var videoSkipReason: String?

    init(id: UUID, position: Int, title: String, author: String, durationMS: Double?, packedAt: String, mode: String,
         paths: Data, source: Data, match: Data, audioMedia: Data?, videoMedia: Data?, albumKey: String, artistKey: String, videoSkipReason: String?) {
        self.id = id
        self.position = position
        self.title = title
        self.author = author
        self.durationMS = durationMS
        self.packedAt = packedAt
        self.mode = mode
        self.paths = paths
        self.source = source
        self.match = match
        self.audioMedia = audioMedia
        self.videoMedia = videoMedia
        self.albumKey = albumKey
        self.artistKey = artistKey
        self.videoSkipReason = videoSkipReason
    }
}

/// Album or artist metadata, stored once however many tracks share it.
@Model
final class StoredMetadata {
    @Attribute(.unique) var key: String
    var json: Data

    init(key: String, json: Data) {
        self.key = key
        self.json = json
    }
}

/// SwiftData copy of the library. `library.json` is still the source of
/// truth; this exists so the migration can be checked on real libraries
/// before anything depends on it.
@MainActor
final class LibraryDatabase {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(url: URL) throws {
        container = try ModelContainer(
            for: StoredTrack.self, StoredMetadata.self,
            configurations: ModelConfiguration(url: url)
        )
    }

    func replaceAll(_ documents: [MediaInfoDocument]) throws {
        for track in try context.fetch(FetchDescriptor<StoredTrack>()) { context.delete(track) }
        for row in try context.fetch(FetchDescriptor<StoredMetadata>()) { context.delete(row) }
        try context.save()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var keys: Set<String> = []

        func share(_ meta: [String: JSONValue]) throws -> String {
            let json = try encoder.encode(meta)
            let key = Hashing.sha256(json)
            if keys.insert(key).inserted {
                context.insert(StoredMetadata(key: key, json: json))
            }
            return key
        }

        for (position, doc) in documents.enumerated() {
            context.insert(StoredTrack(
                id: doc.id,
                position: position,
                title: doc.itemTitle,
                author: doc.itemAuthor,
                durationMS: doc.durationMS,
                packedAt: doc.packedAt,
                mode: doc.mode,
                paths: try encoder.encode(doc.paths),
                source: try encoder.encode(doc.source),
                match: try encoder.encode(doc.match),
                audioMedia: try doc.audioMedia.map { try encoder.encode($0) },
                videoMedia: try doc.videoMedia.map { try encoder.encode($0) },
                albumKey: try share(doc.albumMeta),
                artistKey: try share(doc.authorMeta),
                videoSkipReason: doc.videoSkipReason
            ))
        }
        try context.save()
    }

    func documents() throws -> [MediaInfoDocument] {
        let decoder = JSONDecoder()
        var metadata: [String: [String: JSONValue]] = [:]
        for row in try context.fetch(FetchDescriptor<StoredMetadata>()) {
            metadata[row.key] = try decoder.decode([String: JSONValue].self, from: row.json)
        }

        let tracks = try context.fetch(FetchDescriptor<StoredTrack>(sortBy: [SortDescriptor(\.position)]))
        return try tracks.map { track in
            guard let album = metadata[track.albumKey], let artist = metadata[track.artistKey] else {
                throw LibraryError.decodeFailed("Missing metadata for \(track.title).")
            }
            return MediaInfoDocument(
                id: track.id,
                itemTitle: track.title,
                itemAuthor: track.author,
                albumMeta: album,
                authorMeta: artist,
                paths: try decoder.decode(MediaPaths.self, from: track.paths),
                source: try decoder.decode(MediaSource.self, from: track.source),
                durationMS: track.durationMS,
                match: try decoder.decode(MediaMatch.self, from: track.match),
                packedAt: track.packedAt,
                mode: track.mode,
                audioMedia: try track.audioMedia.map { try decoder.decode(MediaFile.self, from: $0) },
                videoMedia: try track.videoMedia.map { try decoder.decode(MediaFile.self, from: $0) },
                videoSkipReason: track.videoSkipReason
            )
        }
    }
}

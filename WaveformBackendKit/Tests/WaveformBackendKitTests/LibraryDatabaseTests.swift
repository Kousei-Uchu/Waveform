import XCTest
@testable import WaveformBackendKit

@MainActor
final class LibraryDatabaseTests: XCTestCase {
    func testRoundTripKeepsEveryFieldAndOrder() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("library.store")

        let documents = ["B", "A"].map { title in
            MediaInfoDocument(
                itemTitle: title,
                itemAuthor: "Artist",
                albumMeta: ["name": .string("Shared"), "tracks": .number(2)],
                paths: MediaPaths(audio: "Artist/\(title).mp4", assets: ["Artwork/x.jpg"]),
                source: MediaSource(origin: "youtube", youtubeID: title),
                durationMS: 210_123.5,
                packedAt: "2026-12-28T00:00:00Z",
                mode: "audio",
                audioMedia: MediaFile(codec: "aac", container: "mp4", downloadCap: "Balanced")
            )
        }

        try LibraryDatabase(url: url).replaceAll(documents)
        XCTAssertEqual(try LibraryDatabase(url: url).documents(), documents)

        try LibraryDatabase(url: url).replaceAll([documents[1]])
        XCTAssertEqual(try LibraryDatabase(url: url).documents(), [documents[1]])
    }
}

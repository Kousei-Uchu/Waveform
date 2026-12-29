import XCTest
@testable import WaveformBackendKit

private actor FakeServer {
    let body = Data((0..<10).map { UInt8($0) })
    var requested: [Int64] = []
    var failAt: Int64?

    init(failAt: Int64?) { self.failAt = failAt }

    func load(_ start: Int64, _ end: Int64) throws -> Data {
        requested.append(start)
        if start == failAt {
            failAt = nil
            throw URLError(.networkConnectionLost)
        }
        return body.subdata(in: Int(start)..<Int(end) + 1)
    }
}

final class ResumableDownloadsTests: XCTestCase {
    func testRetryOnlyFetchesMissingChunks() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let server = FakeServer(failAt: 8)

        func attempt(_ downloads: ResumableDownloads) async throws -> URL {
            try await downloads.file(key: "vid_140", fileExtension: "mp4", total: 10, chunkSize: 4, concurrency: 1) {
                try await server.load($0, $1)
            }
        }

        do {
            _ = try await attempt(ResumableDownloads(directory: directory))
            XCTFail("first attempt should fail")
        } catch {}

        let file = try await attempt(ResumableDownloads(directory: directory))
        let body = await server.body
        let requested = await server.requested
        XCTAssertEqual(try Data(contentsOf: file), body)
        XCTAssertEqual(requested, [0, 4, 8, 8])
    }
}

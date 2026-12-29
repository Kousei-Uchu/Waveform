import XCTest
@testable import WaveformBackendKit

final class TierSelectionTests: XCTestCase {
    func testAudioPicksClosestBitrate() {
        XCTAssertEqual(TierSelection.audioIndex(bitrates: [130_000, 49_000, 256_000], quality: .dataSaver), 1)
        XCTAssertEqual(TierSelection.audioIndex(bitrates: [130_000, 49_000, 256_000], quality: .balanced), 0)
        XCTAssertNil(TierSelection.audioIndex(bitrates: [], quality: .balanced))
    }

    func testVideoFrameRateOnlyBreaksTies() {
        let options = [
            TierSelection.Video(resolution: 720, isHighFrameRate: false),
            TierSelection.Video(resolution: 1080, isHighFrameRate: true),
            TierSelection.Video(resolution: 1080, isHighFrameRate: false)
        ]
        XCTAssertEqual(TierSelection.videoIndex(options, quality: .balanced), 2)
        XCTAssertEqual(TierSelection.videoIndex(options, quality: .high), 1)
        XCTAssertEqual(TierSelection.videoIndex(options, quality: .compact), 0)
        XCTAssertEqual(TierSelection.videoIndex(options, quality: .pocket), 0)
    }
}

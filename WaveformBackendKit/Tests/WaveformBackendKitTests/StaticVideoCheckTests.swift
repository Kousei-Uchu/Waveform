import XCTest
@testable import WaveformBackendKit

final class StaticVideoCheckTests: XCTestCase {
    private func pattern(shift: Int = 0) -> StaticVideoCheck.Pixels {
        let count = StaticVideoCheck.Pixels.side * StaticVideoCheck.Pixels.side * 4
        return .init(bytes: (0..<count).map { UInt8((($0 / 4) + shift) % 200) }, aspect: 1)
    }

    func testIdenticalAndMovingStills() {
        XCTAssertTrue(StaticVideoCheck.areIdentical([pattern(), pattern(), pattern()]))
        XCTAssertFalse(StaticVideoCheck.areIdentical([pattern(), pattern(shift: 60), pattern()]))
    }

    func testBlackFramesAreNotTreatedAsStatic() {
        let black = StaticVideoCheck.Pixels(bytes: Array(repeating: 0, count: 64 * 64 * 4), aspect: 1)
        XCTAssertFalse(StaticVideoCheck.areIdentical([black, black, black]))
    }

    func testMetadataSignals() {
        XCTAssertTrue(StaticVideoCheck.isTopicChannel("Artist - Topic"))
        XCTAssertFalse(StaticVideoCheck.isTopicChannel("Artist"))
        XCTAssertTrue(StaticVideoCheck.isGeneratedDescription("Provided to YouTube by Label"))
        XCTAssertFalse(StaticVideoCheck.isGeneratedDescription("Official music video"))
    }
}

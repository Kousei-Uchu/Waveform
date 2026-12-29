import XCTest
@testable import WaveformBackendKit

final class AudioMatcherTests: XCTestCase {
    /// Deterministic "music": a new pair of tones every 0.2 seconds.
    private func tones(seconds: Double, seed: UInt64) -> [Float] {
        var state = seed
        func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 40) / Double(1 << 24)
        }
        let note = Int(AudioMatcher.sampleRate / 5)
        var result: [Float] = []
        while result.count < Int(seconds * AudioMatcher.sampleRate) {
            let first = 300 + next() * 1700
            let second = 300 + next() * 1700
            for i in 0..<note {
                let time = Double(i) / AudioMatcher.sampleRate
                result.append(Float(sin(2 * .pi * first * time) + sin(2 * .pi * second * time)) * 0.4)
            }
        }
        return result
    }

    func testFindsSongAfterAnIntroAtADifferentVolume() throws {
        let song = tones(seconds: 20, seed: 1)
        let video = tones(seconds: 3, seed: 2) + song.map { $0 * 0.5 }
        let match = try XCTUnwrap(AudioMatcher.match(
            AudioMatcher.fingerprint(song), AudioMatcher.fingerprint(video), maxOffset: 10
        ))
        XCTAssertEqual(match.offset, 3, accuracy: 0.1)
        XCTAssertTrue(match.isWholeTrack)
    }

    func testUnrelatedAudioIsNotAMatch() {
        let match = AudioMatcher.match(
            AudioMatcher.fingerprint(tones(seconds: 20, seed: 1)),
            AudioMatcher.fingerprint(tones(seconds: 25, seed: 9)),
            maxOffset: 5
        )
        XCTAssertFalse(match?.isWholeTrack ?? false)
    }
}

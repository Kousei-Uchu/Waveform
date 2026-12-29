import AVFoundation
import Accelerate
import Foundation

/// Finds where a song sits inside another recording, such as a music video
/// with an intro. Each frame is reduced to 32 bits describing how energy
/// moves between frequency bands, which ignores volume and survives
/// re-encoding.
public enum AudioMatcher {
    public struct Match: Sendable, Equatable {
        /// Time in the other recording = time in the song + `offset`.
        public let offset: TimeInterval
        /// Fraction of differing bits: about 0.5 for unrelated audio.
        public let bitErrorRate: Double
        /// Fraction of 5-second windows that agree at this offset.
        public let coverage: Double

        /// True only if practically the whole song is there.
        public var isWholeTrack: Bool { bitErrorRate < 0.3 && coverage >= 0.9 }
    }

    static let sampleRate = 11_025.0
    private static let windowSize = 4096
    private static let hop = 512
    private static let bandCount = 33

    public static func match(song: URL, in other: URL, maxOffset: TimeInterval = 180) async throws -> Match? {
        let songSamples = try await samples(from: song)
        let otherSamples = try await samples(from: other)
        return match(fingerprint(songSamples), fingerprint(otherSamples), maxOffset: maxOffset)
    }

    /// `nil` frames are silence, which would otherwise match any silence.
    static func match(_ song: [UInt32?], _ other: [UInt32?], maxOffset: TimeInterval) -> Match? {
        let framesPerSecond = sampleRate / Double(hop)
        let limit = Int(maxOffset * framesPerSecond)
        let audible = song.lazy.filter { $0 != nil }.count
        guard audible > 0 else { return nil }
        let required = Int(Double(audible) * 0.9)

        var best: (offset: Int, rate: Double)?
        for offset in -limit...limit {
            var differing = 0
            var compared = 0
            let lower = max(0, -offset)
            let upper = min(song.count, other.count - offset)
            guard lower < upper else { continue }
            for index in lower..<upper {
                guard let a = song[index], let b = other[index + offset] else { continue }
                differing += (a ^ b).nonzeroBitCount
                compared += 1
            }
            guard compared > 0, compared >= required else { continue }
            let rate = Double(differing) / Double(compared * 32)
            if rate < (best?.rate ?? 1) { best = (offset, rate) }
        }
        guard let best else { return nil }

        return Match(
            offset: Double(best.offset) / framesPerSecond,
            bitErrorRate: best.rate,
            coverage: coverage(song, other, offset: best.offset, window: Int(5 * framesPerSecond))
        )
    }

    private static func coverage(_ song: [UInt32?], _ other: [UInt32?], offset: Int, window: Int) -> Double {
        var good = 0
        var total = 0
        for start in stride(from: 0, to: song.count, by: window) {
            var differing = 0
            var compared = 0
            var audible = 0
            for index in start..<min(start + window, song.count) {
                guard let a = song[index] else { continue }
                audible += 1
                let target = index + offset
                guard other.indices.contains(target), let b = other[target] else { continue }
                differing += (a ^ b).nonzeroBitCount
                compared += 1
            }
            guard audible > 0 else { continue }
            total += 1
            if compared * 2 >= audible, Double(differing) / Double(compared * 32) < 0.35 { good += 1 }
        }
        return total == 0 ? 0 : Double(good) / Double(total)
    }

    static func fingerprint(_ samples: [Float]) -> [UInt32?] {
        let log2n = vDSP_Length(12)
        guard samples.count >= windowSize,
              let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        else { return [] }
        defer { vDSP_destroy_fftsetup(setup) }

        let taper = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: windowSize, isHalfWindow: false)
        let edges = (0...bandCount).map { index -> Int in
            let frequency = 300 * pow(2000.0 / 300, Double(index) / Double(bandCount))
            return Int(frequency * Double(windowSize) / sampleRate)
        }

        var previous: [Float]?
        var result: [UInt32?] = []
        for start in stride(from: 0, through: samples.count - windowSize, by: hop) {
            var real = vDSP.multiply(samples[start..<start + windowSize], taper)
            var imaginary = [Float](repeating: 0, count: windowSize)
            real.withUnsafeMutableBufferPointer { realBuffer in
                imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                    var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imaginaryBuffer.baseAddress!)
                    vDSP_fft_zip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                }
            }

            let bands = (0..<bandCount).map { band -> Float in
                (edges[band]..<edges[band + 1]).reduce(Float(0)) {
                    $0 + real[$1] * real[$1] + imaginary[$1] * imaginary[$1]
                }
            }

            var bits: UInt32 = 0
            if let previous {
                for band in 0..<(bandCount - 1) {
                    let change = (bands[band] - bands[band + 1]) - (previous[band] - previous[band + 1])
                    if change > 0 { bits |= UInt32(1) << UInt32(band) }
                }
            }
            result.append(previous == nil || bands.reduce(0, +) < 1 ? nil : bits)
            previous = bands
        }
        return result
    }

    private static func samples(from url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }

        var result: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = chunk.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { throw CocoaError(.fileReadUnknown) }
            result.append(contentsOf: chunk)
        }
        guard reader.status == .completed else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        return result
    }
}

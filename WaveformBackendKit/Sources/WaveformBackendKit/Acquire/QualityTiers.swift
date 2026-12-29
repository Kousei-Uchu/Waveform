import Foundation

/// Audio tiers. Sizes are estimates for a 3.5-minute song.
public enum AudioQuality: String, Codable, Sendable, CaseIterable, Identifiable {
    case dataSaver
    case balanced

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dataSaver: "Data Saver"
        case .balanced: "Balanced"
        }
    }

    public var subtitle: String {
        switch self {
        case .dataSaver: "AAC 48 kbps, about 1.3 MB per song"
        case .balanced: "AAC 128 kbps, about 3.4 MB per song"
        }
    }

    var targetBitrate: Int {
        switch self {
        case .dataSaver: 48_000
        case .balanced: 128_000
        }
    }
}

/// Video tiers. Sizes include Balanced audio.
public enum VideoQuality: String, Codable, Sendable, CaseIterable, Identifiable {
    case audioOnly
    case pocket
    case compact
    case balanced
    case high

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .audioOnly: "Audio Only"
        case .pocket: "Pocket"
        case .compact: "Compact"
        case .balanced: "Balanced"
        case .high: "High"
        }
    }

    public var subtitle: String {
        switch self {
        case .audioOnly: "No video download"
        case .pocket: "480p, about 21 MB per song"
        case .compact: "720p, about 37 MB per song"
        case .balanced: "1080p30, about 69 MB per song"
        case .high: "1080p60 if uploaded, about 120 MB per song"
        }
    }

    var maxResolution: Int {
        switch self {
        case .audioOnly, .pocket: 480
        case .compact: 720
        case .balanced, .high: 1080
        }
    }
}

/// Pure selection rules, kept apart from YouTubeKit so they can be tested.
enum TierSelection {
    struct Video {
        var resolution: Int
        var isHighFrameRate: Bool
    }

    static func audioIndex(bitrates: [Int], quality: AudioQuality) -> Int? {
        bitrates.indices.min {
            abs(bitrates[$0] - quality.targetBitrate) < abs(bitrates[$1] - quality.targetBitrate)
        }
    }

    /// Highest resolution within the tier, else the smallest one above it.
    /// Frame rate only breaks ties at that resolution.
    static func videoIndex(_ options: [Video], quality: VideoQuality) -> Int? {
        let within = options.map(\.resolution).filter { $0 <= quality.maxResolution }
        guard let resolution = within.max() ?? options.map(\.resolution).min() else { return nil }
        let matches = options.indices.filter { options[$0].resolution == resolution }
        let wantsHighFrameRate = quality == .high
        return matches.first { options[$0].isHighFrameRate == wantsHighFrameRate } ?? matches.first
    }
}

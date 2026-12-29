import Foundation

/// User-facing playback + download/encode settings. Owned separately from
/// `MediaPlayerController` so a settings screen can bind to it directly
/// without needing the whole player.
@MainActor
public final class PlaybackSettingsStore: ObservableObject {
    @Published public var normalizeVolume: Bool {
        didSet { defaults.set(normalizeVolume, forKey: Keys.normalize) }
    }

    /// Seconds of overlap between tracks. `0` disables crossfading.
    @Published public var crossfadeDuration: TimeInterval {
        didSet { defaults.set(crossfadeDuration, forKey: Keys.crossfade) }
    }

    /// Which streams to download. A selection among what YouTube offers,
    /// never a transcode.
    @Published public var audioQuality: AudioQuality {
        didSet { defaults.set(audioQuality.rawValue, forKey: Keys.audioQuality) }
    }

    @Published public var videoQuality: VideoQuality {
        didSet { defaults.set(videoQuality.rawValue, forKey: Keys.videoQuality) }
    }

    /// Off by default: no downloads on mobile data, hotspots or in Low Data Mode.
    @Published public var allowMeteredDownloads: Bool {
        didSet { defaults.set(allowMeteredDownloads, forKey: Keys.allowMetered) }
    }

    /// Opt-in while it's new: `AVPlayer` for local MP4/M4A files.
    @Published public var useNativePlayer: Bool {
        didSet { defaults.set(useNativePlayer, forKey: Keys.useNativePlayer) }
    }

    // MARK: - Shrink (§3) — only consulted when the user explicitly taps
    // Shrink on a library item; never on the download hot path.

    @Published public var shrinkAV1CRF: Int {
        didSet { defaults.set(shrinkAV1CRF, forKey: Keys.av1CRF) }
    }
    @Published public var shrinkAV1Preset: Int {
        didSet { defaults.set(shrinkAV1Preset, forKey: Keys.av1Preset) }
    }
    @Published public var shrinkOpusBitrateKbps: Int {
        didSet { defaults.set(shrinkOpusBitrateKbps, forKey: Keys.opusBitrate) }
    }

    private enum Keys {
        static let normalize = "waveformbackendkit.normalizeVolume"
        static let crossfade = "waveformbackendkit.crossfadeDuration"
        static let resolutionCap = "waveformbackendkit.downloadResolutionCap"
        static let audioQuality = "waveformbackendkit.audioQuality"
        static let videoQuality = "waveformbackendkit.videoQuality"
        static let useNativePlayer = "waveformbackendkit.useNativePlayer"
        static let allowMetered = "waveformbackendkit.allowMeteredDownloads"
        static let av1CRF = "waveformbackendkit.shrinkAV1CRF"
        static let av1Preset = "waveformbackendkit.shrinkAV1Preset"
        static let opusBitrate = "waveformbackendkit.shrinkOpusBitrateKbps"
    }

    /// Where settings are read from and written back to.
    private let defaults: UserDefaults

    public init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults
        self.normalizeVolume = userDefaults.bool(forKey: Keys.normalize)
        self.crossfadeDuration = (userDefaults.object(forKey: Keys.crossfade) as? TimeInterval) ?? 0
        let storedCap = userDefaults.object(forKey: Keys.resolutionCap) as? Int
        let migrated: VideoQuality = switch storedCap {
        case 480: .pocket
        case 720: .compact
        case 0: .high
        default: .balanced
        }
        self.videoQuality = userDefaults.string(forKey: Keys.videoQuality).flatMap(VideoQuality.init(rawValue:)) ?? migrated
        self.audioQuality = userDefaults.string(forKey: Keys.audioQuality).flatMap(AudioQuality.init(rawValue:)) ?? .balanced
        self.useNativePlayer = userDefaults.bool(forKey: Keys.useNativePlayer)
        self.allowMeteredDownloads = userDefaults.bool(forKey: Keys.allowMetered)
        self.shrinkAV1CRF = (userDefaults.object(forKey: Keys.av1CRF) as? Int) ?? 32
        self.shrinkAV1Preset = (userDefaults.object(forKey: Keys.av1Preset) as? Int) ?? 8
        self.shrinkOpusBitrateKbps = (userDefaults.object(forKey: Keys.opusBitrate) as? Int) ?? 128
    }
}

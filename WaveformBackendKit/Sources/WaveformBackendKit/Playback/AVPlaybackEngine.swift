import AVFoundation
import Foundation

#if os(iOS)
import UIKit

private final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
}
#else
import AppKit
#endif

/// `AVPlayer`-backed engine for local MP4/M4A files: hardware decoding, so
/// less battery than VLC. Anything else goes to the fallback engine.
@MainActor
final class AVPlaybackEngine: PlaybackEngine {
    private let player = AVPlayer()
    private var tickTimer: Timer?
    private var endObserver: NSObjectProtocol?
    private var reportedFailure = false

    var onTick: (() -> Void)?
    var onDidReachEnd: (() -> Void)?
    /// Called once if the current item turns out to be unplayable.
    var onFailure: (() -> Void)?

    let videoRenderView: PlaybackPlatformView

    init() {
        #if os(iOS)
        let view = PlayerLayerView()
        view.backgroundColor = .black
        (view.layer as? AVPlayerLayer)?.player = player
        #else
        let view = NSView()
        let layer = AVPlayerLayer(player: player)
        layer.backgroundColor = NSColor.black.cgColor
        view.layer = layer
        view.wantsLayer = true
        #endif
        videoRenderView = view
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible

        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let item = notification.object as? AVPlayerItem else { return }
            let finished = ObjectIdentifier(item)
            MainActor.assumeIsolated {
                guard let self, let current = self.player.currentItem, ObjectIdentifier(current) == finished else { return }
                self.onDidReachEnd?()
            }
        }
    }

    private func tick() {
        if !reportedFailure, player.currentItem?.status == .failed {
            reportedFailure = true
            onFailure?()
            return
        }
        onTick?()
    }

    func load(url: URL, audioSlaveURL: URL?) {
        player.pause()
        reportedFailure = false
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
    }

    func clear() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func play() { player.play() }
    func pause() { player.pause() }

    var isLoaded: Bool { player.currentItem != nil }

    var currentTime: TimeInterval {
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? seconds : 0
    }

    var itemDuration: TimeInterval? {
        guard let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    func seek(to time: TimeInterval) {
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    var volume: Float {
        get { player.volume }
        set { player.volume = newValue }
    }
}

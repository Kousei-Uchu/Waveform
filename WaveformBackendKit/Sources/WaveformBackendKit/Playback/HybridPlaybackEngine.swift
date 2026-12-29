import Foundation

#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Plays local MP4/M4A with `AVPlayer` when enabled, and everything else
/// (streams, Opus/WebM) with the fallback engine.
@MainActor
public final class HybridPlaybackEngine: PlaybackEngine {
    private let native = AVPlaybackEngine()
    private let fallback: PlaybackEngine
    private let prefersNative: @MainActor () -> Bool
    private var active: PlaybackEngine
    private var currentURL: URL?
    private var isPlaying = false

    public var onTick: (() -> Void)?
    public var onDidReachEnd: (() -> Void)?
    public let videoRenderView: PlaybackPlatformView = PlaybackPlatformView()

    public init(fallback: PlaybackEngine, prefersNative: @escaping @MainActor () -> Bool) {
        self.fallback = fallback
        self.prefersNative = prefersNative
        self.active = fallback
        forward(native)
        forward(fallback)
        native.onFailure = { [weak self] in self?.fallBack() }
        show(fallback)
    }

    private func forward(_ engine: PlaybackEngine) {
        engine.onTick = { [weak self, weak engine] in
            guard let self, engine === self.active else { return }
            self.onTick?()
        }
        engine.onDidReachEnd = { [weak self, weak engine] in
            guard let self, engine === self.active else { return }
            self.onDidReachEnd?()
        }
    }

    public func load(url: URL, audioSlaveURL: URL?) {
        let useNative = prefersNative()
            && url.isFileURL
            && audioSlaveURL == nil
            && ["mp4", "m4a"].contains(url.pathExtension.lowercased())
        activate(useNative ? native : fallback)
        currentURL = url
        isPlaying = false
        active.load(url: url, audioSlaveURL: audioSlaveURL)
    }

    private func activate(_ engine: PlaybackEngine) {
        guard engine !== active else { return }
        if active.isLoaded { active.clear() }
        active = engine
        show(engine)
    }

    private func fallBack() {
        guard active === native, let currentURL else { return }
        let volume = native.volume
        let wasPlaying = isPlaying
        activate(fallback)
        fallback.load(url: currentURL, audioSlaveURL: nil)
        fallback.volume = volume
        if wasPlaying { fallback.play() }
    }

    private func show(_ engine: PlaybackEngine) {
        videoRenderView.subviews.forEach { $0.removeFromSuperview() }
        let view = engine.videoRenderView
        view.frame = videoRenderView.bounds
        #if os(iOS)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #else
        view.autoresizingMask = [.width, .height]
        #endif
        videoRenderView.addSubview(view)
    }

    public func clear() {
        currentURL = nil
        isPlaying = false
        active.clear()
    }

    public func play() {
        isPlaying = true
        active.play()
    }

    public func pause() {
        isPlaying = false
        active.pause()
    }

    public var isLoaded: Bool { active.isLoaded }
    public var currentTime: TimeInterval { active.currentTime }
    public var itemDuration: TimeInterval? { active.itemDuration }
    public func seek(to time: TimeInterval) { active.seek(to: time) }

    public var volume: Float {
        get { active.volume }
        set { active.volume = newValue }
    }
}

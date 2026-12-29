import SwiftUI
import WaveformBackendKit

/// Rewritten for v3 (§8): the old vault/single-file-import flow and
/// `MediaLibrary`-era stats ("Archives", "Duplicates Merged") are gone —
/// everything now arrives through the Search & Download screen, and the
/// library is one managed folder owned by `LibraryStore`/`VaultStore`.
/// Adds the things spec §8 calls for that didn't exist before: a
/// Genius-assisted-matching toggle (no token needed — search and Genius
/// are both proxied through `waveform-search-backend` now), a default
/// download resolution cap, and the Shrink AV1/Opus knobs (scoped to
/// Shrink now, not the download hot path — see `PlaybackSettingsStore`).
struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var vaultStore: VaultStore
    @EnvironmentObject private var settings: PlaybackSettingsStore
    @EnvironmentObject private var acquireSettings: AcquireSettingsStore
    @EnvironmentObject private var accessibility: AccessibilitySettingsStore

    #if os(macOS)
    @State private var showingFolderImporter = false
    #endif

    @State private var migrationResult: String?
    @State private var matchReport: [String] = []
    @State private var isMatching = false

    private let crossfadeOptions: [TimeInterval] = [0, 3, 6, 10]

    /// Shared glass panel used as each Section's `listRowBackground` so
    /// sections read as distinct frosted cards instead of one flat sheet
    /// (or a plain black rect once the Form's own background is hidden).
    ///
    /// Deliberately unrounded: a `RoundedRectangle` here would bake corners
    /// into *every row*, not just the section's outer edges — that's what
    /// produced the bumpy, non-joining seams. A flat `Rectangle` lets the
    /// Form's own grouped-style clipping round only the section as a whole,
    /// same as the system default look with a plain color/material fill.
    private var sectionGlassBackground: some View {
        Rectangle()
            .liquidGlassIfAvailable(in: Rectangle(), tinted: true)
    }

    var body: some View {
        NavigationStack {
            Form {
                librarySection
                acquireSection
                downloadsSection
                if ShrinkSupport.runner != nil {
                    shrinkSection
                }
                playbackSection
                accessibilitySection
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
#if os(iOS)
.containerBackground(.clear, for: .navigation)
#endif
#if os(macOS)
            .fileImporter(
                isPresented: $showingFolderImporter,
                allowedContentTypes: [.folder]
            ) { result in
                if case .success(let url) = result {
                    vaultStore.relocate(to: url)
                }
            }
#endif
        }
    }

    // MARK: - Library

    @ViewBuilder
    private var librarySection: some View {
        Section {
            LabeledContent("Folder", value: vaultStore.libraryRootURL.lastPathComponent)
            Button("Check Database Migration") {
                do {
                    let count = try library.checkDatabaseMigration()
                    migrationResult = "Passed: \(count) tracks match."
                } catch {
                    migrationResult = "Failed: \(error.localizedDescription)"
                }
            }
            Button(isMatching ? "Comparing…" : "Check Audio Matches") {
                Task { await buildMatchReport() }
            }
            .disabled(isMatching)
            if !matchReport.isEmpty {
                Text(matchReport.joined(separator: "\n"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let migrationResult {
                Text(migrationResult)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #if os(macOS)
            Button("Change Library Folder…") { showingFolderImporter = true }
            #endif
            if let error = vaultStore.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            LabeledContent("Items", value: "\(library.items.count)")
            LabeledContent("Albums", value: "\(library.albums.count)")
            LabeledContent("Artists", value: "\(library.artists.count)")
        } header: {
            Text("Library")
        } footer: {
            #if os(iOS)
            Text("Your library lives in this app's folder in the Files app, under \"On My iPhone → Waveform.\" Everything arrives through the Search tab — there's no separate import step.")
            #else
            Text("Everything arrives through the Search tab — there's no separate import step.")
            #endif
        }
        .listRowBackground(sectionGlassBackground)
    }

    // MARK: - Search & Download credentials (§8)

    @ViewBuilder
    private var acquireSection: some View {
        Section {
            Toggle("Genius-Assisted Matching", isOn: $acquireSettings.useGeniusMatching)
            Toggle("Conservative Matching", isOn: $acquireSettings.conservativeMatching)
        } header: {
            Text("Search & Download")
        } footer: {
            Text(acquireFooter)
        }
        .listRowBackground(sectionGlassBackground)
    }

    private var acquireFooter: String {
        var lines = ["Genius-Assisted Matching improves music-video matching by checking a song's Genius page for its official video before falling back to plain YouTube search — no account or token needed."]
        lines.append("Conservative Matching holds back a download whose audio or video match scored too low to trust, asking first instead of guessing — if only one of audio/video is confident, the other is skipped until you confirm.")
        return lines.joined(separator: " ")
    }

    // MARK: - Downloads

    /// Read-only: compares each song's audio with its video's soundtrack.
    private func buildMatchReport() async {
        isMatching = true
        defer { isMatching = false }
        matchReport = []
        for item in library.items {
            guard let song = item.fileURL(for: .audio), let video = item.fileURL(for: .video) else { continue }
            let title = item.info.itemTitle
            do {
                if let match = try await AudioMatcher.match(song: song, in: video) {
                    let numbers = String(format: "offset %.2f s, error %.3f, coverage %.0f%%",
                                         match.offset, match.bitErrorRate, match.coverage * 100)
                    matchReport.append("\(title): \(match.isWholeTrack ? "match" : "no match"), \(numbers)")
                } else {
                    matchReport.append("\(title): no overlap")
                }
            } catch {
                matchReport.append("\(title): couldn't read (\(error.localizedDescription))")
            }
        }
        if matchReport.isEmpty {
            matchReport = ["No tracks have both audio and video."]
        }
    }

    private func qualityLabel(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var downloadsSection: some View {
        Section {
            Toggle("Download on Metered Networks", isOn: $settings.allowMeteredDownloads)
        } header: {
            Text("Downloads")
        } footer: {
            Text("When off, nothing downloads on mobile data or hotspots. To protect a metered home network, turn on Low Data Mode for it.")
        }
        .listRowBackground(sectionGlassBackground)

        Section {
            Picker("Audio Quality", selection: $settings.audioQuality) {
                ForEach(AudioQuality.allCases) { quality in
                    qualityLabel(quality.title, quality.subtitle).tag(quality)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Audio Quality")
        }
        .listRowBackground(sectionGlassBackground)

        Section {
            Picker("Video Quality", selection: $settings.videoQuality) {
                ForEach(VideoQuality.allCases) { quality in
                    qualityLabel(quality.title, quality.subtitle).tag(quality)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Video Quality")
        } footer: {
            Text("Sizes are estimates for a 3.5-minute song.")
        }
        .listRowBackground(sectionGlassBackground)
    }

    // MARK: - Shrink (§3)

    @ViewBuilder
    private var shrinkSection: some View {
        Section {
            Stepper(value: $settings.shrinkAV1CRF, in: 0...63) {
                LabeledContent("AV1 Quality (CRF)", value: "\(settings.shrinkAV1CRF)")
            }
            Stepper(value: $settings.shrinkAV1Preset, in: 0...13) {
                LabeledContent("AV1 Preset", value: "\(settings.shrinkAV1Preset)")
            }
            Stepper(value: $settings.shrinkOpusBitrateKbps, in: 64...320, step: 16) {
                LabeledContent("Opus Bitrate", value: "\(settings.shrinkOpusBitrateKbps) kbps")
            }
        } header: {
            Text("Shrink")
        } footer: {
            Text("These are the starting values offered on an item's Shrink screen — the rare re-encode-to-AV1/Opus action for an oversized download, not something every download pays for. Lower CRF and lower preset numbers mean higher quality and larger files; higher Opus bitrate means better audio quality and larger files.")
        }
        .listRowBackground(sectionGlassBackground)
    }

    // MARK: - Playback

    @ViewBuilder
    private var playbackSection: some View {
        Section {
            Toggle("Normalize Volume", isOn: $settings.normalizeVolume)
            Toggle("Native Player (Beta)", isOn: $settings.useNativePlayer)
            Picker("Crossfade", selection: $settings.crossfadeDuration) {
                ForEach(crossfadeOptions, id: \.self) { duration in
                    Text(duration == 0 ? "Off" : "\(Int(duration))s").tag(duration)
                }
            }
        } header: {
            Text("Playback")
        } footer: {
            Text("Normalize Volume turns down tracks that are louder than average; it can't boost quiet tracks. Crossfade overlaps the end of one track with the start of the next — audio only.")
        }
        .listRowBackground(sectionGlassBackground)
    }

    // MARK: - Accessibility

    @ViewBuilder
    private var accessibilitySection: some View {
        Section {
            Toggle("Use OpenDyslexic Font", isOn: $accessibility.useOpenDyslexicFont)
            Toggle("Disable Liquid Glass", isOn: $accessibility.disableLiquidGlass)
            Toggle("Disable Accent Color Swapping", isOn: $accessibility.disableAccentColorSwapping)
        } header: {
            Text("Accessibility")
        } footer: {
            Text("OpenDyslexic requires the font to be added to the app first — this only sets the preference. Disabling accent color swapping keeps tint colors fixed to the app's default theme instead of shifting per track. Disabling Liquid Glass replaces frosted surfaces with a plain material.")
        }
        .listRowBackground(sectionGlassBackground)
    }
}

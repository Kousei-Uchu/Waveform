import Foundation

/// Ranged downloads that survive failures and app restarts. Completed chunks
/// are recorded on disk, keyed by the stream's identity rather than its URL
/// (YouTube URLs expire). Two requests for the same stream share one transfer.
public actor ResumableDownloads {
    public static let shared = ResumableDownloads()

    public typealias ProgressHandler = @Sendable (FetchProgress) -> Void
    /// Returns the bytes in the inclusive range `start...end`.
    public typealias RangeLoader = @Sendable (_ start: Int64, _ end: Int64) async throws -> Data

    private struct Manifest: Codable {
        var total: Int64
        var chunkSize: Int64
        var done: Set<Int>
    }

    private let directory: URL
    private var running: [String: Task<Void, Error>] = [:]
    private var listeners: [String: [ProgressHandler]] = [:]
    private var manifests: [String: Manifest] = [:]

    public init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WaveformPartial", isDirectory: true)
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        Self.purge(directory, olderThan: 3 * 24 * 60 * 60)
    }

    /// Downloads (or finishes downloading) the stream and returns a private
    /// temp file that the caller owns.
    public func file(
        key: String,
        fileExtension: String,
        total: Int64,
        chunkSize: Int64 = 2 * 1024 * 1024,
        concurrency: Int = 6,
        onProgress: ProgressHandler? = nil,
        load: @escaping RangeLoader
    ) async throws -> URL {
        let data = directory.appendingPathComponent("\(key).\(fileExtension)")
        if let onProgress {
            listeners[key, default: []].append(onProgress)
        }

        let task: Task<Void, Error>
        if let existing = running[key] {
            task = existing
        } else {
            task = Task {
                defer {
                    self.running[key] = nil
                    self.listeners[key] = nil
                }
                try await self.download(key: key, to: data, total: total, chunkSize: chunkSize, concurrency: concurrency, load: load)
            }
            running[key] = task
        }
        try await task.value

        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)
        do {
            try FileManager.default.linkItem(at: data, to: copy)
        } catch {
            try FileManager.default.copyItem(at: data, to: copy)
        }
        return copy
    }

    public func cancel(key: String) {
        running[key]?.cancel()
    }

    /// Frees the cache once everything for these videos is in the library.
    public func discard(videoIDs: [String]) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where videoIDs.contains(where: { name.hasPrefix("\($0)_") }) {
            guard !running.keys.contains(where: { name.hasPrefix("\($0).") }) else { continue }
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private func download(
        key: String,
        to data: URL,
        total: Int64,
        chunkSize: Int64,
        concurrency: Int,
        load: @escaping RangeLoader
    ) async throws {
        var manifest = Manifest(total: total, chunkSize: chunkSize, done: [])
        if FileManager.default.fileExists(atPath: data.path),
           let saved = try? Data(contentsOf: manifestURL(key)),
           let decoded = try? JSONDecoder().decode(Manifest.self, from: saved),
           decoded.total == total, decoded.chunkSize == chunkSize {
            manifest = decoded
        } else {
            _ = FileManager.default.createFile(atPath: data.path, contents: nil)
        }
        manifests[key] = manifest
        report(key)

        let count = Int((total + chunkSize - 1) / chunkSize)
        let pending = (0..<count).filter { !manifest.done.contains($0) }

        try await withThrowingTaskGroup(of: Void.self) { group in
            var next = 0
            while next < min(concurrency, pending.count) {
                group.addTask(operation: chunkJob(pending[next], key: key, file: data, total: total, chunkSize: chunkSize, load: load))
                next += 1
            }
            while let _ = try await group.next() {
                if next < pending.count {
                    group.addTask(operation: chunkJob(pending[next], key: key, file: data, total: total, chunkSize: chunkSize, load: load))
                    next += 1
                }
            }
        }
    }

    private nonisolated func chunkJob(
        _ index: Int,
        key: String,
        file: URL,
        total: Int64,
        chunkSize: Int64,
        load: @escaping RangeLoader
    ) -> @Sendable () async throws -> Void {
        let start = Int64(index) * chunkSize
        let end = min(start + chunkSize, total) - 1
        return {
            let bytes = try await load(start, end)
            guard Int64(bytes.count) == end - start + 1 else { throw URLError(.networkConnectionLost) }
            try await self.store(bytes, index: index, at: start, key: key, file: file)
        }
    }

    private func store(_ bytes: Data, index: Int, at offset: Int64, key: String, file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        try handle.write(contentsOf: bytes)

        manifests[key]?.done.insert(index)
        if let manifest = manifests[key] {
            try JSONEncoder().encode(manifest).write(to: manifestURL(key), options: .atomic)
        }
        report(key)
    }

    private func report(_ key: String) {
        guard let manifest = manifests[key] else { return }
        let written = min(Int64(manifest.done.count) * manifest.chunkSize, manifest.total)
        for listener in listeners[key] ?? [] {
            listener(FetchProgress(bytesWritten: written, totalBytes: manifest.total))
        }
    }

    private func manifestURL(_ key: String) -> URL {
        directory.appendingPathComponent("\(key).json")
    }

    private static func purge(_ directory: URL, olderThan age: TimeInterval) {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        for file in files {
            let modified = (try? file.resourceValues(forKeys: Set(keys)))?.contentModificationDate
            if let modified, modified.timeIntervalSinceNow < -age {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }
}

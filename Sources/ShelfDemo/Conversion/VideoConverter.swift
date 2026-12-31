import AVFoundation
import Foundation

/// AVFoundation-backed video conversion using modern async asset loading and
/// `AVAssetExportSession.export(to:as:)` (macOS 15+). Cancellation is
/// cooperative: call `cancel()` on the returned `Handle`.
enum VideoConverter {
    final class Handle: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Void, Never>?
        private weak var session: AVAssetExportSession?
        private var cancelled = false

        func attach(task: Task<Void, Never>) {
            lock.lock()
            let alreadyCancelled = cancelled
            self.task = task
            lock.unlock()
            if alreadyCancelled { task.cancel() }
        }

        func attach(session: AVAssetExportSession) {
            lock.lock()
            let alreadyCancelled = cancelled
            self.session = session
            lock.unlock()
            if alreadyCancelled { session.cancelExport() }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let t = task
            let s = session
            lock.unlock()
            t?.cancel()
            s?.cancelExport()
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    /// Returns the destination URL on success.
    /// `progress` is called on the main queue with values in 0...1.
    static func convertToMP4(
        source: URL,
        progress: @escaping (Double) -> Void,
        completion: @escaping (Result<URL, ConversionError>) -> Void
    ) -> Handle? {
        guard FileManager.default.fileExists(atPath: source.path) else {
            completion(.failure(.sourceMissing))
            return nil
        }

        let handle = Handle()
        let task = Task.detached(priority: .userInitiated) {
            await runConversion(
                source: source,
                handle: handle,
                progress: progress,
                completion: completion
            )
        }
        handle.attach(task: task)
        return handle
    }

    // MARK: - Internals

    private static func runConversion(
        source: URL,
        handle: Handle,
        progress: @escaping (Double) -> Void,
        completion: @escaping (Result<URL, ConversionError>) -> Void
    ) async {
        let asset = AVURLAsset(url: source)

        let readable: Bool
        do {
            readable = try await asset.load(.isReadable)
        } catch {
            readable = false
        }
        if handle.isCancelled || Task.isCancelled {
            await MainActor.run { completion(.failure(.cancelled)) }
            return
        }
        guard readable else {
            await MainActor.run { completion(.failure(.sourceUnreadable)) }
            return
        }

        let preset = await canPassthrough(asset: asset)
            ? AVAssetExportPresetPassthrough
            : AVAssetExportPresetHighestQuality

        let finalDest: URL
        do {
            finalDest = try resolveDestination(for: source)
        } catch {
            await MainActor.run { completion(.failure(.destinationUnwritable)) }
            return
        }

        let tempURL = finalDest
            .deletingPathExtension()
            .appendingPathExtension("part\(UUID().uuidString.prefix(8))")
            .appendingPathExtension("mp4")

        guard let export = AVAssetExportSession(asset: asset, presetName: preset) else {
            await MainActor.run {
                completion(.failure(.encodingFailed(reason: "export session unavailable")))
            }
            return
        }
        export.shouldOptimizeForNetworkUse = true
        handle.attach(session: export)

        if #available(macOS 15.0, *) {
            let progressTask = Task.detached {
                for await state in export.states(updateInterval: 0.1) {
                    if Task.isCancelled { break }
                    if case .exporting(let p) = state {
                        let fraction = p.fractionCompleted
                        await MainActor.run { progress(fraction) }
                    }
                }
            }
            defer { progressTask.cancel() }

            do {
                try await export.export(to: tempURL, as: .mp4)
                if handle.isCancelled || Task.isCancelled {
                    try? FileManager.default.removeItem(at: tempURL)
                    await MainActor.run { completion(.failure(.cancelled)) }
                    return
                }
                try FileManager.default.moveItem(at: tempURL, to: finalDest)
                await MainActor.run {
                    progress(1.0)
                    completion(.success(finalDest))
                }
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: tempURL)
                await MainActor.run { completion(.failure(.cancelled)) }
            } catch {
                try? FileManager.default.removeItem(at: tempURL)
                let isCancel = handle.isCancelled || Task.isCancelled
                    || (error as NSError).code == NSUserCancelledError
                if isCancel {
                    await MainActor.run { completion(.failure(.cancelled)) }
                } else {
                    await MainActor.run {
                        completion(.failure(.encodingFailed(reason: error.localizedDescription)))
                    }
                }
            }
        } else {
            export.outputURL = tempURL
            export.outputFileType = .mp4

            let progressTask = Task.detached {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    if Task.isCancelled { break }
                    let p = Double(export.progress)
                    await MainActor.run { progress(p) }
                }
            }
            defer { progressTask.cancel() }

            await exportLegacy(export, handle: handle)

            let status = export.status
            let errorMessage = export.error?.localizedDescription ?? "unknown error"
            let cancelled = handle.isCancelled
            await MainActor.run {
                switch status {
                case .completed where !cancelled:
                    do {
                        try FileManager.default.moveItem(at: tempURL, to: finalDest)
                        progress(1.0)
                        completion(.success(finalDest))
                    } catch {
                        try? FileManager.default.removeItem(at: tempURL)
                        completion(.failure(.destinationUnwritable))
                    }
                case .cancelled, .completed:
                    try? FileManager.default.removeItem(at: tempURL)
                    completion(.failure(.cancelled))
                case .failed:
                    try? FileManager.default.removeItem(at: tempURL)
                    completion(.failure(.encodingFailed(reason: errorMessage)))
                default:
                    try? FileManager.default.removeItem(at: tempURL)
                    completion(.failure(.encodingFailed(reason: "unexpected status")))
                }
            }
        }
    }

    @available(macOS, introduced: 13.0, deprecated: 15.0)
    private static func exportLegacy(_ export: AVAssetExportSession, handle: Handle) async {
        await withCheckedContinuation { continuation in
            if handle.isCancelled {
                export.cancelExport()
                continuation.resume()
                return
            }
            export.exportAsynchronously {
                continuation.resume()
            }
        }
    }

    private static func canPassthrough(asset: AVAsset) async -> Bool {
        // Pass-through is safe when every video track is H.264 and every
        // audio track is AAC. (No tracks → also safe; just a remux.)
        guard let videoTracks = try? await asset.loadTracks(withMediaType: .video),
              let audioTracks = try? await asset.loadTracks(withMediaType: .audio)
        else { return false }
        for track in videoTracks {
            if !(await trackHasFormat(track, fourCC: "avc1")) { return false }
        }
        for track in audioTracks {
            if !(await trackHasFormat(track, fourCC: "mp4a")) { return false }
        }
        return true
    }

    private static func trackHasFormat(_ track: AVAssetTrack, fourCC: String) async -> Bool {
        guard let descs = try? await track.load(.formatDescriptions) else {
            return false
        }
        return descs.allSatisfy { desc in
            let code = CMFormatDescriptionGetMediaSubType(desc)
            let bytes = Array(fourCC.utf8)
            guard bytes.count == 4 else { return false }
            let expected = (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                |  UInt32(bytes[3])
            return code == expected
        }
    }

    private static func resolveDestination(for source: URL) throws -> URL {
        let stem = source.deletingPathExtension().lastPathComponent
        let preferred = source
            .deletingLastPathComponent()
            .appendingPathComponent(stem)
            .appendingPathExtension("mp4")
        let candidate = UniqueDestination.url(preferred: preferred)

        let probe = candidate
            .deletingPathExtension()
            .appendingPathExtension("probe\(UUID().uuidString.prefix(6))")
        do {
            try Data().write(to: probe)
            try? FileManager.default.removeItem(at: probe)
            return candidate
        } catch {
            let cache = try FileManager.default.url(
                for: .cachesDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appendingPathComponent("Dropshit/Converted", isDirectory: true)
            try FileManager.default.createDirectory(
                at: cache, withIntermediateDirectories: true
            )
            let p = cache.appendingPathComponent(stem).appendingPathExtension("mp4")
            return UniqueDestination.url(preferred: p)
        }
    }
}

import AVFoundation
import CryptoKit
import Foundation

struct PreparedMedia: Sendable {
    let url: URL
    let transcoded: Bool
}

/// AVFoundation cannot open MKV, WebM, AV1 or Opus files. This converts only
/// those files (stream-copying H.264/HEVC when possible) into a cached MP4 or
/// M4A and leaves normal files untouched.
enum PlaybackTranscoder {
    static let cacheDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("genA/transcodes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var failureMessage: String {
        ffmpeg() == nil
            ? "This format needs FFmpeg. Install it with “brew install ffmpeg”."
            : "Couldn't convert this file for playback."
    }

    static func prepare(_ source: URL, kind: MediaKind) async -> PreparedMedia? {
        guard FileManager.default.fileExists(atPath: source.path) else { return nil }
        let destination = cacheURL(for: source, kind: kind)
        return await TranscodeCoordinator.shared.prepare(source, kind: kind, destination: destination)
    }

    fileprivate static func resolve(_ source: URL, kind: MediaKind, destination: URL) async -> PreparedMedia? {
        let info = await FFProbe.probe(url: source)
        if !needsConversion(info), await isPlayable(source) {
            return PreparedMedia(url: source, transcoded: false)
        }

        if FileManager.default.fileExists(atPath: destination.path), valid(destination) {
            return PreparedMedia(url: destination, transcoded: true)
        }

        guard let ffmpeg = ffmpeg() else { return nil }
        let ok = await transcode(ffmpeg: ffmpeg, source: source, destination: destination, kind: kind, info: info)
        return ok ? PreparedMedia(url: destination, transcoded: true) : nil
    }

    /// AVFoundation sometimes says a file is "playable" even when its codec has
    /// no decoder on this Mac (AV1 MP4 is the usual trap). Trust ffprobe's
    /// codec name over `AVAsset.isPlayable` for those cases.
    private static func needsConversion(_ info: FFProbeInfo?) -> Bool {
        guard let info else { return false }
        let videoCodecs: Set<String> = ["h264", "hevc", "prores", "mpeg2video", "mpeg4"]
        let audioCodecs: Set<String> = ["aac", "mp3", "alac", "flac", "opus", "vorbis"]
        if info.hasVideo, !videoCodecs.contains(info.videoCodec.lowercased()) {
            return true
        }
        if info.hasAudio {
            let codec = info.audioCodec.lowercased()
            if !audioCodecs.contains(codec), !codec.hasPrefix("pcm_") {
                return true
            }
        }
        return false
    }

    static func isPlayable(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard (try? await asset.load(.isPlayable)) == true else { return false }
        let video = (try? await asset.loadTracks(withMediaType: .video))?.isEmpty == false
        let audio = (try? await asset.loadTracks(withMediaType: .audio))?.isEmpty == false
        return video || audio
    }

    static func ffmpeg() -> URL? {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("ffmpeg"),
           FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        return nil
    }

    private static func cacheURL(for source: URL, kind: MediaKind) -> URL {
        let attributes = try? FileManager.default.attributesOfItem(atPath: source.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(source.path)|\(size)|\(Int(modified))"
        let digest = SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return cacheDirectory
            .appendingPathComponent(digest)
            .appendingPathExtension(kind == .video ? "mp4" : "m4a")
    }

    private static func transcode(ffmpeg: URL,
                                  source: URL,
                                  destination: URL,
                                  kind: MediaKind,
                                  info: FFProbeInfo?) async -> Bool {
        let temporary = destination
            .deletingPathExtension()
            .appendingPathExtension("part-\(UUID().uuidString.prefix(6)).\(destination.pathExtension)")
        try? FileManager.default.removeItem(at: temporary)

        let videoCodec = info?.videoCodec.lowercased() ?? ""
        let audioCodec = info?.audioCodec.lowercased() ?? ""
        let canCopyVideo = kind == .video && (videoCodec == "h264" || videoCodec == "hevc")

        var arguments = [
            "-hide_banner", "-loglevel", "error", "-nostdin", "-y",
            "-hwaccel", "auto",
            "-i", source.path
        ]

        if kind == .video {
            arguments += ["-map", "0:v:0"]
            if info?.hasAudio != false {
                arguments += ["-map", "0:a:0?"]
            }
            if canCopyVideo {
                arguments += ["-c:v", "copy"]
                if videoCodec == "hevc" {
                    arguments += ["-tag:v", "hvc1"]
                }
            } else {
                arguments += [
                    "-c:v", "h264_videotoolbox",
                    "-b:v", "9M", "-maxrate", "12M", "-bufsize", "18M",
                    "-vf", "scale=-2:min(1080\\,ih)",
                    "-pix_fmt", "yuv420p",
                    "-threads", "0"
                ]
            }
            if ["aac", "mp3", "alac"].contains(audioCodec) {
                arguments += ["-c:a", "copy"]
            } else {
                arguments += ["-c:a", "aac", "-b:a", "384k"]
            }
        } else {
            arguments += ["-vn", "-c:a", "aac", "-b:a", "256k"]
        }

        arguments += ["-movflags", "+faststart", "-sn", "-dn", temporary.path]

        let log = cacheDirectory.appendingPathComponent("ffmpeg.log")
        if run(ffmpeg, arguments: arguments, log: log), valid(temporary) {
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.moveItem(at: temporary, to: destination)
            let ok = FileManager.default.fileExists(atPath: destination.path)
            if ok { trimCache(keeping: 2) }
            return ok
        }

        // Software encoder fallback for Macs or codecs without VideoToolbox support.
        if kind == .video, !canCopyVideo,
           let index = arguments.firstIndex(of: "h264_videotoolbox") {
            var fallback = arguments
            fallback[index] = "libx264"
            fallback.insert(contentsOf: ["-preset", "veryfast", "-crf", "20"], at: index + 1)
            fallback[fallback.count - 1] = temporary.path
            if run(ffmpeg, arguments: fallback, log: log), valid(temporary) {
                try? FileManager.default.removeItem(at: destination)
                try? FileManager.default.moveItem(at: temporary, to: destination)
                let ok = FileManager.default.fileExists(atPath: destination.path)
                if ok { trimCache(keeping: 2) }
                return ok
            }
        }

        try? FileManager.default.removeItem(at: temporary)
        return false
    }

    private static func run(_ ffmpeg: URL, arguments: [String], log: URL) -> Bool {
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = arguments
        process.standardOutput = Pipe()

        FileManager.default.createFile(atPath: log.path, contents: nil)
        let logHandle = try? FileHandle(forWritingTo: log)
        if let logHandle {
            process.standardError = logHandle
        } else {
            process.standardError = Pipe()
        }

        do {
            try process.run()
        } catch {
            try? logHandle?.close()
            return false
        }

        process.waitUntilExit()
        let status = process.terminationStatus
        try? logHandle?.close()
        return status == 0
    }

    private static func valid(_ url: URL) -> Bool {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return size > 1024
    }

    /// Keep the cache bounded: a converted 4K film can be hundreds of MB, and
    /// the user asked for leftovers to disappear. The two newest conversions
    /// stay for instant replay; everything older is removed after a new one is
    /// written. Stale `.part-*` files from killed conversions are removed too.
    private static func trimCache(keeping keep: Int) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return }

        var completed: [(url: URL, date: Date)] = []
        let cutoff = Date().addingTimeInterval(-3600)
        for file in files {
            if file.lastPathComponent.contains(".part-") {
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                if (values?.contentModificationDate ?? .distantPast) < cutoff {
                    try? FileManager.default.removeItem(at: file)
                }
                continue
            }
            let ext = file.pathExtension.lowercased()
            if ext == "mp4" || ext == "m4a" {
                let values = try? file.resourceValues(forKeys: keys)
                completed.append((file, values?.contentModificationDate ?? .distantPast))
            }
        }

        for entry in completed.sorted(by: { $0.date > $1.date }).dropFirst(max(0, keep)) {
            try? FileManager.default.removeItem(at: entry.url)
        }
    }
}

/// Coalesces concurrent requests for the same source into one conversion.
private actor TranscodeCoordinator {
    static let shared = TranscodeCoordinator()

    private var jobs: [String: Task<PreparedMedia?, Never>] = [:]

    func prepare(_ source: URL, kind: MediaKind, destination: URL) async -> PreparedMedia? {
        let key = destination.path
        if let job = jobs[key] {
            return await job.value
        }

        let job = Task.detached(priority: .userInitiated) {
            await PlaybackTranscoder.resolve(source, kind: kind, destination: destination)
        }
        jobs[key] = job

        let result = await job.value
        jobs[key] = nil
        return result
    }
}

import Foundation

struct FFProbeInfo {
    var duration: Double = 0
    var hasVideo = false
    var hasAudio = false
    var width = 0
    var height = 0
    var frameRate: Double = 0
    var sampleRate: Double = 0
    var channels = 0
    var videoCodec = ""
    var audioCodec = ""
    var bitrate: Double = 0
    var title: String?
    var artist: String?
    var album: String?
}

/// Reads container/codec facts with ffprobe, including MKV and WebM files
/// that AVFoundation refuses to open.
enum FFProbe {
    static func executable() -> URL? {
        let candidates = [
            "/opt/homebrew/bin/ffprobe",
            "/usr/local/bin/ffprobe",
            "/usr/bin/ffprobe"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("ffprobe"),
           FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        return nil
    }

    static func probe(url: URL) async -> FFProbeInfo? {
        guard let tool = executable() else { return nil }

        let process = Process()
        process.executableURL = tool
        process.arguments = [
            "-v", "error",
            "-print_format", "json",
            "-show_format",
            "-show_streams",
            url.path
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle(forWritingAtPath: "/dev/null")

        do {
            try process.run()
        } catch {
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        var info = FFProbeInfo()
        let format = root["format"] as? [String: Any] ?? [:]
        info.duration = number(format["duration"])

        if let tags = format["tags"] as? [String: Any] {
            readTags(tags, into: &info)
        }

        let streams = root["streams"] as? [[String: Any]] ?? []
        for stream in streams {
            let type = stream["codec_type"] as? String ?? ""
            let disposition = stream["disposition"] as? [String: Any] ?? [:]
            let attachedPicture = (disposition["attached_pic"] as? NSNumber)?.intValue == 1
            if type == "video", !attachedPicture, !info.hasVideo {
                info.hasVideo = true
                info.width = Int(number(stream["width"]))
                info.height = Int(number(stream["height"]))
                info.videoCodec = stream["codec_name"] as? String ?? ""
                info.frameRate = rate(stream["avg_frame_rate"] as? String)
                    ?? rate(stream["r_frame_rate"] as? String) ?? 0
                if info.duration <= 0 { info.duration = number(stream["duration"]) }
                if info.bitrate <= 0 { info.bitrate = number(stream["bit_rate"]) }
            } else if type == "audio", !info.hasAudio {
                info.hasAudio = true
                info.audioCodec = stream["codec_name"] as? String ?? ""
                info.sampleRate = number(stream["sample_rate"])
                info.channels = Int(number(stream["channels"]))
                if info.duration <= 0 { info.duration = number(stream["duration"]) }
                if info.bitrate <= 0 { info.bitrate = number(stream["bit_rate"]) }
            }
            if let tags = stream["tags"] as? [String: Any] {
                readTags(tags, into: &info)
            }
        }

        guard info.hasVideo || info.hasAudio else { return nil }
        return info
    }

    private static func readTags(_ tags: [String: Any], into info: inout FFProbeInfo) {
        for (key, value) in tags {
            guard let text = value as? String, !text.isEmpty else { continue }
            switch key.lowercased() {
            case "title":
                if info.title == nil { info.title = text }
            case "artist", "album_artist":
                if info.artist == nil { info.artist = text }
            case "album":
                if info.album == nil { info.album = text }
            default:
                break
            }
        }
    }

    private static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) ?? 0 }
        return 0
    }

    private static func rate(_ value: String?) -> Double? {
        guard let value, !value.isEmpty else { return nil }
        let parts = value.split(separator: "/")
        if parts.count == 2,
           let numerator = Double(parts[0]),
           let denominator = Double(parts[1]),
           denominator > 0 {
            return numerator / denominator
        }
        return Double(value)
    }
}

import Foundation
import CoreGraphics

enum MediaKind: String, Codable, Sendable {
    case audio, video

    var label: String { self == .video ? "Video" : "Audio" }
    var symbol: String { self == .video ? "film" : "waveform" }
}

struct MediaPalette: Codable, Hashable, Sendable {
    var primary: String = "#D97757"
    var secondary: String = "#B4553B"
    var glow: String = "#EFD8C8"
    var deep: String = "#2B1B15"

    static let clay = MediaPalette()

    var primaryColor: String { primary }
}

struct MediaItem: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var path: String
    var title: String
    var artist: String
    var album: String
    var kind: MediaKind
    var duration: Double = 0
    var artwork: Data? = nil
    var addedAt: Date = Date()
    var width: Int = 0
    var height: Int = 0
    var frameRate: Double = 0
    var sampleRate: Double = 0
    var channels: Int = 0
    var codec: String = ""
    var bitrate: Double = 0
    var palette: MediaPalette = .clay

    init(path: String) {
        let url = URL(fileURLWithPath: path)
        self.path = path
        self.title = url.deletingPathExtension().lastPathComponent
        self.artist = "Unknown artist"
        self.album = url.deletingLastPathComponent().lastPathComponent
        self.kind = MediaItem.kind(forExtension: url.pathExtension)
    }

    static func kind(forExtension ext: String) -> MediaKind {
        let video: Set<String> = ["mp4", "mov", "m4v", "mkv", "avi", "webm", "mpg", "mpeg", "ts", "m2ts", "3gp", "flv", "wmv"]
        return video.contains(ext.lowercased()) ? .video : .audio
    }

    var url: URL { URL(fileURLWithPath: path) }

    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    var aspect: CGFloat {
        width > 0 && height > 0 ? CGFloat(width) / CGFloat(height) : 16.0 / 9.0
    }

    var durationText: String {
        guard duration.isFinite, duration > 0 else { return "--:--" }
        return MediaItem.clock(duration)
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    var detailLine: String {
        if kind == .video {
            let res = width > 0 ? "\(width)×\(height)" : ""
            let fps = frameRate > 0 ? String(format: "%.0f fps", frameRate) : ""
            let br = bitrate > 0 ? String(format: "%.1f Mb/s", bitrate / 1_000_000) : ""
            return [res, fps, codec, br].filter { !$0.isEmpty }.joined(separator: "  ·  ")
        }
        let sr = sampleRate > 0 ? String(format: "%.1f kHz", sampleRate / 1000) : ""
        let ch = channels == 1 ? "mono" : (channels == 2 ? "stereo" : (channels > 2 ? "\(channels) ch" : ""))
        let br = bitrate > 0 ? String(format: "%.0f kb/s", bitrate / 1000) : ""
        return [sr, ch, codec, br].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}

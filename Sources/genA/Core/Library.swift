import AppKit
import AVFoundation
import Foundation

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, audio, video
    var id: String { rawValue }
    var label: String { self == .all ? "All" : (self == .audio ? "Audio" : "Video") }
}

final class LibraryStore: ObservableObject {
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var importStatus: String?
    @Published private(set) var totalDuration: Double = 0

    private var saveTask: DispatchWorkItem?

    static let mediaExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "alac", "ogg", "opus", "caf", "wma",
        "mp4", "mov", "m4v", "mkv", "avi", "webm", "mpg", "mpeg", "ts", "m2ts", "3gp", "flv", "wmv"
    ]

    private var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("genA", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("library.json")
    }

    init() {
        load()
    }

    // MARK: Queries

    func filtered(_ filter: LibraryFilter, search: String) -> [MediaItem] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            guard filter == .all || item.kind.rawValue == filter.rawValue else { return false }
            guard !needle.isEmpty else { return true }
            return item.title.lowercased().contains(needle)
                || item.artist.lowercased().contains(needle)
                || item.album.lowercased().contains(needle)
        }
    }

    func item(id: UUID?) -> MediaItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    // MARK: Mutation

    func add(urls: [URL]) {
        let expanded = expand(urls)
        guard !expanded.isEmpty else { return }
        let known = Set(items.map(\.path))
        let fresh = expanded.filter { !known.contains($0.path) }
        guard !fresh.isEmpty else {
            setStatus(nil)
            return
        }
        setStatus("Reading \(fresh.count) file\(fresh.count == 1 ? "" : "s")…")

        Task.detached(priority: .userInitiated) { [weak self] in
            var discovered: [MediaItem] = []
            for url in fresh {
                if let item = await MediaProbe.probe(url: url) {
                    discovered.append(item)
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.items.append(contentsOf: discovered)
                self.items.sort { $0.addedAt > $1.addedAt }
                self.recount()
                self.setStatus(nil)
                self.persist()
            }
        }
    }

    func remove(ids: Set<UUID>) {
        items.removeAll { ids.contains($0.id) }
        recount()
        persist()
    }

    func refreshPalette(for id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let image = ArtworkCache.shared.image(for: items[idx].artwork)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        items[idx].palette = PaletteEngine.palette(title: items[idx].title, image: image)
        persist()
    }

    func reload() {
        load()
    }

    func revealInFinder(_ item: MediaItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([MediaItem].self, from: data) else {
            recount()
            return
        }
        items = decoded.sorted { $0.addedAt > $1.addedAt }
        recount()
    }

    private func persist() {
        saveTask?.cancel()
        let snapshot = items
        let url = storeURL
        let task = DispatchWorkItem {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: [.atomic])
        }
        saveTask = task
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.6, execute: task)
    }

    private func recount() {
        totalDuration = items.reduce(0) { $0 + ($1.duration.isFinite ? $1.duration : 0) }
    }

    private func setStatus(_ text: String?) {
        DispatchQueue.main.async { self.importStatus = text }
    }

    private func expand(_ urls: [URL]) -> [URL] {
        var result: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                guard let enumerator = fm.enumerator(at: url,
                                                     includingPropertiesForKeys: [.isRegularFileKey],
                                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                for case let file as URL in enumerator where LibraryStore.isMedia(file) {
                    result.append(file)
                }
            } else if LibraryStore.isMedia(url) {
                result.append(url)
            }
        }
        return result
    }

    static func isMedia(_ url: URL) -> Bool {
        mediaExtensions.contains(url.pathExtension.lowercased())
    }
}

enum MediaProbe {
    static func probe(url: URL) async -> MediaItem? {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        var item = MediaItem(path: url.path)

        do {
            let duration = try await asset.load(.duration)
            if duration.seconds.isFinite { item.duration = max(0, duration.seconds) }
        } catch {
            return nil
        }

        if let metadata = try? await asset.load(.commonMetadata) {
            for entry in metadata {
                guard let key = entry.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let text = try? await entry.load(.stringValue), !text.isEmpty {
                        item.title = text
                    }
                case .commonKeyArtist:
                    if let text = try? await entry.load(.stringValue), !text.isEmpty {
                        item.artist = text
                    }
                case .commonKeyAlbumName:
                    if let text = try? await entry.load(.stringValue), !text.isEmpty {
                        item.album = text
                    }
                case .commonKeyArtwork:
                    if let data = try? await entry.load(.dataValue) {
                        item.artwork = data
                    }
                default:
                    break
                }
            }
        }

        var videoImage: CGImage?
        if let track = try? await asset.loadTracks(withMediaType: .video).first {
            item.kind = .video
            if let size = try? await track.load(.naturalSize),
               let transform = try? await track.load(.preferredTransform) {
                let transformed = size.applying(transform)
                item.width = Int(abs(transformed.width).rounded())
                item.height = Int(abs(transformed.height).rounded())
            }
            if let rate = try? await track.load(.nominalFrameRate), rate > 0 {
                item.frameRate = Double(rate)
            }
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                item.bitrate = Double(rate)
            }
            if let descriptions = try? await track.load(.formatDescriptions),
               let first = descriptions.first {
                item.codec = MediaProbe.codecName(for: CMFormatDescriptionGetMediaSubType(first))
            }
            if item.artwork == nil, item.duration > 0.4 {
                videoImage = await frameGrab(asset: asset, at: min(item.duration * 0.12, 6))
                if let videoImage, let data = ImageTools.jpeg(from: videoImage, maxDimension: 1000) {
                    item.artwork = data
                }
            }
        } else if let track = try? await asset.loadTracks(withMediaType: .audio).first {
            item.kind = .audio
            if let descriptions = try? await track.load(.formatDescriptions),
               let first = descriptions.first {
                item.codec = MediaProbe.codecName(for: CMFormatDescriptionGetMediaSubType(first))
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee {
                    item.sampleRate = asbd.mSampleRate
                    item.channels = Int(asbd.mChannelsPerFrame)
                }
            }
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                item.bitrate = Double(rate)
            }
        } else {
            return nil
        }

        if item.artwork != nil {
            let source = ArtworkCache.shared.image(for: item.artwork)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            item.palette = PaletteEngine.palette(title: item.title, image: source)
        } else if let videoImage {
            item.palette = PaletteEngine.palette(title: item.title, image: videoImage)
        } else {
            item.palette = PaletteEngine.fallback(title: item.title)
        }

        return item
    }

    private static func frameGrab(asset: AVAsset, at seconds: Double) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        if let result = try? await generator.image(at: time) {
            return result.image
        }
        return nil
    }

    private static func codecName(for fourCC: FourCharCode) -> String {
        switch fourCC {
        case kCMVideoCodecType_H264: return "H.264"
        case kCMVideoCodecType_HEVC: return "HEVC"
        case kCMVideoCodecType_AppleProRes422: return "ProRes 422"
        case kCMVideoCodecType_AppleProRes422HQ: return "ProRes 422 HQ"
        case kCMVideoCodecType_AppleProRes4444: return "ProRes 4444"
        case kCMVideoCodecType_VP9: return "VP9"
        case kAudioFormatMPEG4AAC: return "AAC"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatLinearPCM: return "PCM"
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatOpus: return "Opus"
        default:
            let bytes: [UInt8] = [
                UInt8((fourCC >> 24) & 0xFF),
                UInt8((fourCC >> 16) & 0xFF),
                UInt8((fourCC >> 8) & 0xFF),
                UInt8(fourCC & 0xFF)
            ]
            let text = String(bytes: bytes, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? "Media" : text.uppercased()
        }
    }
}

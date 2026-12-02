import AppKit
import Combine
import Foundation

/// Keeps matched metadata for every file path, fetches it politely in the
/// background, and persists it so the home page is instant on next launch.
final class MetadataStore: ObservableObject {
    @Published private(set) var entries: [String: MediaMetadata] = [:]
    @Published private(set) var loading: Set<String> = []

    private var inFlight: Set<String> = []
    private let lock = NSLock()
    private var saveWork: DispatchWorkItem?

    private var storeURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("genA", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("metadata.json")
    }

    init() {
        load()
    }

    // MARK: Reads

    func metadata(for item: MediaItem?) -> MediaMetadata? {
        guard let item else { return nil }
        return entries[item.path]
    }

    func poster(for item: MediaItem?) -> NSImage? {
        guard let data = metadata(for: item)?.poster else { return nil }
        return ArtworkCache.shared.image(for: data)
    }

    func wide(for item: MediaItem?) -> NSImage? {
        guard let item else { return nil }
        if let data = entries[item.path]?.wide, let image = ArtworkCache.shared.image(for: data) {
            return image
        }
        if let image = poster(for: item) {
            return image
        }
        return ArtworkCache.shared.image(for: item)
    }

    func isSeries(_ item: MediaItem) -> Bool {
        guard let meta = entries[item.path] else { return false }
        return meta.season != nil || meta.provider == "TVmaze"
    }

    func displayTitle(_ item: MediaItem) -> String {
        if let title = entries[item.path]?.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        return item.title
    }

    func displayArtist(_ item: MediaItem) -> String {
        guard let meta = entries[item.path] else { return item.artist }
        if meta.season != nil {
            if let episodeTitle = meta.episodeTitle, !episodeTitle.isEmpty { return episodeTitle }
            if let studio = meta.studio, !studio.isEmpty { return studio }
        }
        if let studio = meta.studio, !studio.isEmpty { return studio }
        return item.artist
    }

    func subtitle(for item: MediaItem) -> String {
        guard let meta = entries[item.path] else { return item.kind.label }
        var parts: [String] = []
        if let year = meta.yearText { parts.append(year) }
        if let episode = meta.episodeText { parts.append(episode) } else if let genre = meta.genreText { parts.append(genre) }
        if parts.isEmpty { parts.append(item.kind.label) }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: Fetch

    func bootstrap(_ items: [MediaItem]) {
        fetch(Array(items.prefix(18)))
    }

    func fetch(_ items: [MediaItem], force: Bool = false) {
        guard !items.isEmpty else { return }
        var scheduled: [MediaItem] = []

        lock.lock()
        for item in items {
            guard !inFlight.contains(item.path) else { continue }
            if !force, let existing = entries[item.path], existing.isPopulated, !existing.unresolved {
                continue
            }
            inFlight.insert(item.path)
            scheduled.append(item)
        }
        lock.unlock()

        guard !scheduled.isEmpty else { return }
        DispatchQueue.main.async {
            self.loading.formUnion(scheduled.map(\.path))
        }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            for item in scheduled {
                let meta = await MetadataClient.fetch(for: item)
                DispatchQueue.main.async {
                    self.entries[item.path] = meta
                    self.loading.remove(item.path)
                    self.lock.lock()
                    self.inFlight.remove(item.path)
                    self.lock.unlock()
                    self.persist()
                }
            }
        }
    }

    func refresh(_ item: MediaItem) {
        fetch([item], force: true)
    }

    func refreshAll(_ items: [MediaItem]) {
        fetch(items, force: true)
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([String: MediaMetadata].self, from: data) else {
            return
        }
        entries = decoded
    }

    private func persist() {
        saveWork?.cancel()
        let snapshot = entries
        let url = storeURL
        let work = DispatchWorkItem {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0, execute: work)
    }
}

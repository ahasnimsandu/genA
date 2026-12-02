import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

final class AppModel: ObservableObject {
    static let shared = AppModel()

    let library = LibraryStore()
    let engine = MediaEngine()
    let metadata = MetadataStore()
    let thermal = ThermalGuard()

    @Published var thermalLimited = false
    @Published var home = true
    @Published var detail: MediaItem?
    @Published var recentPaths: [String] = []

    @Published var settings: Settings {
        didSet {
            SettingsStore.save(settings)
            engine.apply(settings)
            engine.setThermalLimited(settings.thermalProtection && thermal.limited)
            engine.volume = settings.preferredVolume
            if settings.onlineMetadata, !oldValue.onlineMetadata {
                metadata.bootstrap(library.items)
            }
        }
    }
    @Published var selection: UUID?
    @Published var filter: LibraryFilter = .all
    @Published var search: String = ""
    @Published var studioOpen: Bool
    @Published var dropActive = false
    @Published var toast: String?

    private var toastWork: DispatchWorkItem?

    private init() {
        let loaded = SettingsStore.load()
        settings = loaded
        studioOpen = !loaded.hideInspector
        engine.apply(loaded)
        engine.volume = loaded.preferredVolume
        recentPaths = UserDefaults.standard.stringArray(forKey: "genA.recent") ?? []

        library.onImport = { [weak self] items in
            guard let self, self.settings.onlineMetadata else { return }
            self.metadata.fetch(items)
        }
        if loaded.onlineMetadata {
            metadata.bootstrap(library.items)
        }

        thermalLimited = thermal.limited
        engine.setThermalLimited(loaded.thermalProtection && thermal.limited)
        thermal.onChange = { [weak self] limited in
            guard let self else { return }
            self.thermalLimited = limited
            self.engine.setThermalLimited(self.settings.thermalProtection && limited)
            if limited {
                self.show("Mac is warm — MetalFX and motion smoothing are paused")
            } else if self.settings.thermalProtection {
                self.show("Temperatures normal — MetalFX restored")
            }
        }
    }

    // MARK: Theme

    var accentOption: AccentOption {
        AccentOption.all.first { $0.name == settings.accent } ?? AccentOption.all[0]
    }

    var isDark: Bool {
        switch settings.appearance {
        case .daylight:
            return false
        case .nocturne:
            return true
        case .system:
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    var theme: Theme {
        Theme(dark: isDark,
              accentHex: accentOption.hex,
              cornerRadius: CGFloat(settings.cornerRadius),
              glass: settings.glass)
    }

    var palette: MediaPalette {
        engine.item?.palette ?? MediaPalette.clay
    }

    var collectionTitle: String {
        switch filter {
        case .all: return "Library"
        case .audio: return "Audio"
        case .video: return "Film"
        }
    }

    // MARK: Actions

    var recentItems: [MediaItem] {
        recentPaths.compactMap { path in library.items.first { $0.path == path } }
    }

    func play(_ item: MediaItem) {
        selection = item.id
        detail = nil
        home = false
        let filtered = library.filtered(filter, search: search)
        let queue = filtered.contains(where: { $0.id == item.id }) ? filtered : library.items
        engine.play(item, queue: queue.isEmpty ? [item] : queue)
        recordRecent(item)
        LastPlayed.record(item)
        if settings.onlineMetadata {
            metadata.fetch([item])
        }
    }

    func openDetail(_ item: MediaItem) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
            detail = item
            if settings.onlineMetadata, metadata.metadata(for: item)?.isPopulated != true {
                metadata.fetch([item])
            }
        }
    }

    func closeDetail() {
        detail = nil
    }

    func goHome() {
        detail = nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.92)) {
            home = true
        }
    }

    func refreshMetadata(for item: MediaItem) {
        metadata.refresh(item)
        show("Looking up details for “\(metadata.displayTitle(item))”")
    }

    func refreshAllMetadata() {
        guard !library.items.isEmpty else { return }
        metadata.refreshAll(library.items)
        show("Refreshing details for \(library.items.count) item\(library.items.count == 1 ? "" : "s")")
    }

    /// Files opened from Finder or passed on the command line.
    func openExternally(_ urls: [URL]) {
        let media = urls.filter { LibraryStore.isMedia($0) }
        guard !media.isEmpty else { return }

        if let existing = media.first.flatMap({ url in library.items.first { $0.path == url.path } }) {
            play(existing)
            return
        }

        library.add(urls: media) { [weak self] added in
            guard let self else { return }
            let match = media.first.flatMap { url in added.first { $0.path == url.path } } ?? added.first
            if let match {
                self.play(match)
            } else {
                self.show("Couldn't read that file")
            }
        }
    }

    private func recordRecent(_ item: MediaItem) {
        var paths = recentPaths.filter { $0 != item.path }
        paths.insert(item.path, at: 0)
        if paths.count > 14 { paths = Array(paths.prefix(14)) }
        recentPaths = paths
        UserDefaults.standard.set(paths, forKey: "genA.recent")
    }

    func togglePlay() {
        engine.togglePlay()
    }

    func toggleFullScreen() {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
        window.toggleFullScreen(nil)
    }

    func verifyLibrary() {
        library.verifyLibrary { [weak self] corrected in
            guard let self else { return }
            if corrected == 0 {
                self.show("Library verified — every file matches its real streams")
            } else {
                self.show("Library verified — corrected \(corrected) mismatched file\(corrected == 1 ? "" : "s")")
            }
        }
    }

    func showAboutPanel() {
        let credits = NSAttributedString(
            string: "Made by Ahas\nLive for IU",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "genA",
            .credits: credits
        ])
    }

    func openFiles() {
        let panel = NSOpenPanel()
        panel.title = "Add to genA"
        panel.message = "Choose audio or video files, or a folder to scan."
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audiovisualContent, .audio, .movie]
        guard panel.runModal() == .OK else { return }
        library.add(urls: panel.urls)
    }

    func reveal(_ item: MediaItem) {
        library.revealInFinder(item)
    }

    func remove(_ item: MediaItem) {
        if engine.item?.id == item.id {
            engine.seek(to: 0)
        }
        library.remove(ids: [item.id])
        if selection == item.id { selection = nil }
        show("Removed “\(item.title)” from the library")
    }

    func acceptDrop(_ providers: [NSItemProvider]) -> Bool {
        let lock = NSLock()
        var urls: [URL] = []
        let group = DispatchGroup()

        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.dropActive = false
            guard !urls.isEmpty else {
                self.show("That didn't look like a media file")
                return
            }
            self.library.add(urls: urls)
        }
        return true
    }

    func show(_ message: String) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            toast = message
        }
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.28)) {
                self?.toast = nil
            }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
    }

    func bindEQ(_ index: Int) -> Binding<Double> {
        Binding(
            get: { [weak self] in self?.settings.eq[index] ?? 0 },
            set: { [weak self] value in self?.settings.eq[index] = value }
        )
    }
}

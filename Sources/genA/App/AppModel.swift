import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

final class AppModel: ObservableObject {
    static let shared = AppModel()

    let library = LibraryStore()
    let engine = MediaEngine()

    @Published var settings: Settings {
        didSet {
            SettingsStore.save(settings)
            engine.apply(settings)
            engine.volume = settings.preferredVolume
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

    func play(_ item: MediaItem) {
        selection = item.id
        let list = library.filtered(filter, search: search)
        engine.play(item, queue: list)
    }

    func togglePlay() {
        engine.togglePlay()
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

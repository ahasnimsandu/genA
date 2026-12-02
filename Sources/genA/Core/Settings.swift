import Foundation

enum LoopMode: String, Codable, CaseIterable, Identifiable {
    case off, one, all
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "Off"
        case .one: return "One"
        case .all: return "Queue"
        }
    }
    var symbol: String { self == .one ? "repeat.1" : "repeat" }
}

enum UpscaleMode: String, Codable, CaseIterable, Identifiable {
    case off, auto, maximum
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "Off"
        case .auto: return "Auto"
        case .maximum: return "Maximum"
        }
    }
    var detail: String {
        switch self {
        case .off: return "Native decode, straight to the display."
        case .auto: return "MetalFX spatial upscaling when the window grows past the source."
        case .maximum: return "Always reconstruct at 2× with MetalFX, then fit the window."
        }
    }
}

enum BackdropStyle: String, Codable, CaseIterable, Identifiable {
    case paper, aurora, bloom, cover
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paper: return "Paper"
        case .aurora: return "Aurora"
        case .bloom: return "Bloom"
        case .cover: return "Cover"
        }
    }
}

enum VisualizerStyle: String, Codable, CaseIterable, Identifiable {
    case ribbon, bars, bloom, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ribbon: return "Ribbon"
        case .bars: return "Bars"
        case .bloom: return "Bloom"
        case .off: return "Off"
        }
    }
}

enum SpatialProfile: String, Codable, CaseIterable, Identifiable {
    case cinema, studio, ambience, lateNight
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cinema: return "Cinema"
        case .studio: return "Studio"
        case .ambience: return "Ambience"
        case .lateNight: return "Late Night"
        }
    }
    var detail: String {
        switch self {
        case .cinema: return "Wide front stage, deep room, generous low end."
        case .studio: return "Flat and truthful. Monitors at arm's length."
        case .ambience: return "Intimate club, close reflections, warm tail."
        case .lateNight: return "Compressed dynamics so quiet detail stays audible."
        }
    }
    /// Wet/dry amount for the HRTF room. Deliberately restrained: enough to
    /// place the mix in a room, never enough to smear dialogue.
    var reverb: Double {
        switch self {
        case .cinema: return 18
        case .studio: return 6
        case .ambience: return 26
        case .lateNight: return 10
        }
    }
    var rolloff: Double {
        switch self {
        case .cinema: return 1.35
        case .studio: return 0.55
        case .ambience: return 1.0
        case .lateNight: return 0.8
        }
    }
    /// Targeted band trims applied on top of the user EQ when a profile is chosen.
    var trims: [Double] {
        switch self {
        case .cinema: return [3.5, 2.5, 0.8, -0.2, -0.6, 0.4, 1.2, 1.6, 0.8, -0.4]
        case .studio: return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .ambience: return [2.0, 1.6, 0.4, -0.4, 0.6, 1.0, 1.2, 0.8, 0.2, -0.6]
        case .lateNight: return [1.2, 1.0, 0.4, 0.8, 1.4, 1.8, 2.0, 1.2, 0.2, -1.0]
        }
    }
    var room: SpatialRoom {
        switch self {
        case .cinema: return SpatialRoom(room: 0.55, density: 0.7, hrtf: true, distance: 6.0)
        case .studio: return SpatialRoom(room: 0.18, density: 0.35, hrtf: true, distance: 1.6)
        case .ambience: return SpatialRoom(room: 0.72, density: 0.55, hrtf: true, distance: 3.2)
        case .lateNight: return SpatialRoom(room: 0.30, density: 0.4, hrtf: true, distance: 2.4)
        }
    }
}

struct SpatialRoom: Sendable {
    var room: Double
    var density: Double
    var hrtf: Bool
    var distance: Double
}

enum EQPreset: String, CaseIterable, Identifiable {
    case flat, voice, lowEnd, air, cinema
    var id: String { rawValue }
    var label: String {
        switch self {
        case .flat: return "Flat"
        case .voice: return "Voice"
        case .lowEnd: return "Low End"
        case .air: return "Air"
        case .cinema: return "Cinema"
        }
    }
    var gains: [Double] {
        switch self {
        case .flat: return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .voice: return [-3, -2, -1, 0.5, 2.5, 3.5, 3, 1.5, 0, -1]
        case .lowEnd: return [6, 5, 3, 1, 0, -0.5, -1, -1, -0.5, 0]
        case .air: return [-1, -1, 0, 0.5, 1, 1.5, 2.5, 3.5, 4, 3]
        case .cinema: return [4, 3, 1, -0.5, -1, 0.5, 1.5, 2, 1, -1]
        }
    }
}

enum SpectrumTilt: String, Codable, CaseIterable, Identifiable {
    case natural, warm, bright
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var factor: Float {
        switch self {
        case .natural: return 1.0
        case .warm: return 1.25
        case .bright: return 0.8
        }
    }
}

struct Settings: Codable, Equatable {
    // Appearance
    var appearance: AppearanceMode = .system
    var accent: String = "Clay"
    var cornerRadius: Double = 20
    var glass: Double = 0.72
    var backdrop: BackdropStyle = .aurora
    var animateBackdrop: Bool = true
    var visualizer: VisualizerStyle = .ribbon
    var typeTracking: Double = 0.02
    var hideInspector: Bool = false

    // Playback
    var upscale: UpscaleMode = .maximum
    var interpolate: Bool = true
    var interpolationStrength: Double = 1.0
    var speed: Double = 1.0
    var loop: LoopMode = .all
    var shuffle: Bool = false
    var spatialAudio: Bool = true
    var spatialProfile: SpatialProfile = .cinema
    var spatialStrength: Double = 1.0
    var thermalProtection: Bool = true
    var eq: [Double] = Array(repeating: 0, count: 10)
    var preamp: Double = 0
    var spectrumTilt: SpectrumTilt = .natural
    var preferredVolume: Double = 0.8
    var onlineMetadata: Bool = true

    static let `default` = Settings()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appearance = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? .system
        accent = try c.decodeIfPresent(String.self, forKey: .accent) ?? "Clay"
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 20
        glass = try c.decodeIfPresent(Double.self, forKey: .glass) ?? 0.72
        backdrop = try c.decodeIfPresent(BackdropStyle.self, forKey: .backdrop) ?? .aurora
        animateBackdrop = try c.decodeIfPresent(Bool.self, forKey: .animateBackdrop) ?? true
        visualizer = try c.decodeIfPresent(VisualizerStyle.self, forKey: .visualizer) ?? .ribbon
        typeTracking = try c.decodeIfPresent(Double.self, forKey: .typeTracking) ?? 0.02
        hideInspector = try c.decodeIfPresent(Bool.self, forKey: .hideInspector) ?? false
        upscale = try c.decodeIfPresent(UpscaleMode.self, forKey: .upscale) ?? .maximum
        interpolate = try c.decodeIfPresent(Bool.self, forKey: .interpolate) ?? true
        interpolationStrength = try c.decodeIfPresent(Double.self, forKey: .interpolationStrength) ?? 1.0
        speed = try c.decodeIfPresent(Double.self, forKey: .speed) ?? 1.0
        loop = try c.decodeIfPresent(LoopMode.self, forKey: .loop) ?? .all
        shuffle = try c.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
        spatialAudio = try c.decodeIfPresent(Bool.self, forKey: .spatialAudio) ?? true
        spatialProfile = try c.decodeIfPresent(SpatialProfile.self, forKey: .spatialProfile) ?? .cinema
        spatialStrength = try c.decodeIfPresent(Double.self, forKey: .spatialStrength) ?? 1.0
        thermalProtection = try c.decodeIfPresent(Bool.self, forKey: .thermalProtection) ?? true
        eq = try c.decodeIfPresent([Double].self, forKey: .eq) ?? Array(repeating: 0, count: 10)
        preamp = try c.decodeIfPresent(Double.self, forKey: .preamp) ?? 0
        spectrumTilt = try c.decodeIfPresent(SpectrumTilt.self, forKey: .spectrumTilt) ?? .natural
        preferredVolume = try c.decodeIfPresent(Double.self, forKey: .preferredVolume) ?? 0.8
        onlineMetadata = try c.decodeIfPresent(Bool.self, forKey: .onlineMetadata) ?? true
    }
}

final class SettingsStore {
    private static let key = "genA.settings.v1"

    static func load() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: key),
              var settings = try? JSONDecoder().decode(Settings.self, from: data) else {
            return .default
        }
        // v1.1 turns the picture pipeline up to MetalFX 2× maximum once. The
        // Studio switch can still return to Auto/Off, and the thermal guard
        // drops it automatically when the Mac runs warm.
        if !UserDefaults.standard.bool(forKey: "genA.maximumMigrated") {
            settings.upscale = .maximum
            UserDefaults.standard.set(true, forKey: "genA.maximumMigrated")
            save(settings)
        }
        return settings
    }

    static func save(_ settings: Settings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

import AVFoundation
import AppKit
import Combine
import MetalKit
import QuartzCore

/// genA's playback engine.
///
/// Video runs through AVPlayer + a zero-copy Metal surface; audio runs through
/// the dedicated AVAudioEngine graph. One clock, one queue, one spectrum.
final class MediaEngine: NSObject, ObservableObject {
    @Published private(set) var item: MediaItem?
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var queue: [MediaItem] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var videoActive = false
    @Published private(set) var errorText: String?
    @Published private(set) var note: String = ""
    @Published private(set) var preparing = false
    @Published private(set) var upscaling = false
    @Published private(set) var interpolating = false
    @Published private(set) var thermalLimited = false
    @Published var volume: Double = 0.8 {
        didSet { applyVolume() }
    }

    let spectrum = SpectrumFeed()
    let videoView: MTKView

    private let player = AVPlayer()
    private let spectrumAnalyzer = SpectrumAnalyzer(bandCount: 64)
    private var renderer: VideoRenderer?
    private var sound: SoundEngine?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var audioTap: VideoAudioTap?
    private var settings = Settings()
    private var ticker: Timer?
    private var endObserver: NSObjectProtocol?
    private var frameInterval: Double = 1.0 / 24
    private var spectrumMap: [[Float]] = []
    private var peakBands = [Float](repeating: 0, count: 64)
    private var preparedForPlayback = false
    private var prepareToken = UUID()

    override init() {
        let device = MTLCreateSystemDefaultDevice()
        videoView = MTKView(frame: NSRect(x: 0, y: 0, width: 960, height: 540), device: device)
        super.init()

        if let device {
            let renderer = VideoRenderer(view: videoView, device: device)
            renderer.frameSource = { [weak self] in self?.currentFrames() ?? [] }
            renderer.update(options: renderOptions())
            self.renderer = renderer
        } else {
            errorText = "This Mac has no Metal device, so video rendering is unavailable."
        }

        player.actionAtItemEnd = .pause
        player.volume = Float(volume)
        player.automaticallyWaitsToMinimizeStalling = true

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let ended = notification.object as? AVPlayerItem,
                  ended === self.player.currentItem else { return }
            self.handleEnd()
        }

        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    deinit {
        ticker?.invalidate()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }

    // MARK: Public state

    var hasItem: Bool { item != nil }

    func setThermalLimited(_ limited: Bool) {
        thermalLimited = limited
        videoView.preferredFramesPerSecond = limited ? 30 : 120
        renderer?.update(options: renderOptions())
    }

    func apply(_ newSettings: Settings) {
        settings = newSettings
        sound?.apply(newSettings)
        player.volume = Float(volume)
        if videoActive {
            player.rate = isPlaying ? Float(max(0.25, min(2, newSettings.speed))) : 0
        }
        if let currentItem = player.currentItem {
            currentItem.allowedAudioSpatializationFormats = newSettings.spatialAudio ? .monoStereoAndMultichannel : []
        }
        renderer?.update(options: renderOptions())
    }

    // MARK: Queue

    func play(_ media: MediaItem, queue newQueue: [MediaItem], startAt: Double = 0) {
        let list = newQueue.isEmpty ? [media] : newQueue
        queue = list
        index = list.firstIndex(where: { $0.id == media.id }) ?? 0
        load(media, autoplay: true, startAt: startAt)
    }

    func next() {
        guard !queue.isEmpty else { return }
        if settings.shuffle, queue.count > 1 {
            var candidate = Int.random(in: 0..<queue.count)
            if candidate == index { candidate = (candidate + 1) % queue.count }
            index = candidate
        } else {
            var candidate = index + 1
            if candidate >= queue.count {
                guard settings.loop == .all else { return }
                candidate = 0
            }
            index = candidate
        }
        load(queue[index], autoplay: true, startAt: 0)
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if position > 3.5 {
            seek(to: 0)
            return
        }
        var candidate = index - 1
        if candidate < 0 {
            guard settings.loop == .all else { return }
            candidate = queue.count - 1
        }
        index = candidate
        load(queue[index], autoplay: true, startAt: 0)
    }

    func togglePlay() {
        guard let item, !preparing else { return }
        if isPlaying {
            if item.kind == .audio {
                sound?.pause()
            } else {
                player.pause()
            }
            isPlaying = false
            videoView.isPaused = true
            spectrum.live = false
            return
        }
        if position >= max(0, duration - 0.15) {
            seek(to: 0)
        }
        if item.kind == .audio {
            sound?.resume()
        } else {
            player.play()
            player.rate = Float(max(0.25, min(2, settings.speed)))
            videoView.isPaused = false
        }
        isPlaying = true
        spectrum.live = true
    }

    func seek(to seconds: Double) {
        guard let item else { return }
        let target = max(0, min(seconds, duration))
        position = target
        peakBands = [Float](repeating: 0, count: 64)
        if item.kind == .audio {
            sound?.seek(to: target, playing: isPlaying)
        } else {
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
            renderer?.reset()
        }
    }

    func skip(by delta: Double) {
        seek(to: position + delta)
    }

    // MARK: Loading

    private func load(_ media: MediaItem, autoplay: Bool, startAt: Double) {
        stopCurrent()
        item = media
        duration = media.duration
        position = startAt
        errorText = nil
        note = ""
        spectrumMap = []
        peakBands = [Float](repeating: 0, count: 64)
        spectrumAnalyzer.reset()
        spectrum.clear()
        videoActive = media.kind == .video
        frameInterval = media.kind == .video && media.frameRate > 1
            ? 1 / media.frameRate
            : 1.0 / 24

        if media.kind == .video {
            prepareVideo(media, autoplay: autoplay, startAt: startAt)
        } else {
            prepareAudio(media, autoplay: autoplay, startAt: startAt)
        }
        renderer?.update(options: renderOptions())
        isPlaying = false
    }

    private func stopCurrent() {
        prepareToken = UUID()
        preparing = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        videoOutput = nil
        audioTap = nil
        sound?.unload()
        sound = nil
        videoView.isPaused = true
        spectrum.live = false
        upscaling = false
        interpolating = false
        renderer?.reset()
    }

    private func prepareAudio(_ media: MediaItem, autoplay: Bool, startAt: Double) {
        let token = UUID()
        prepareToken = token
        preparing = true
        note = "Preparing “\(media.title)”…"
        Task.detached(priority: .userInitiated) { [weak self] in
            let prepared = await PlaybackTranscoder.prepare(media.url, kind: .audio)
            DispatchQueue.main.async {
                guard let self, self.prepareToken == token, self.item?.id == media.id else { return }
                self.preparing = false
                guard let prepared else {
                    self.errorText = PlaybackTranscoder.failureMessage
                    self.note = ""
                    self.isPlaying = false
                    return
                }
                self.note = prepared.transcoded ? "Converted for playback with FFmpeg" : ""
                self.startAudio(media, source: prepared.url, autoplay: autoplay, startAt: startAt)
            }
        }
    }

    private func startAudio(_ media: MediaItem, source: URL, autoplay: Bool, startAt: Double) {
        let engine = SoundEngine(analyzer: spectrumAnalyzer)
        engine.onFinished = { [weak self] in self?.handleEnd() }
        sound = engine
        do {
            try engine.load(url: source)
            engine.apply(settings)
            engine.setVolume(volume)
            if autoplay {
                engine.play(from: startAt, rate: settings.speed)
            } else {
                engine.seek(to: startAt, playing: false)
            }
            if let engineNote = engine.note, !engineNote.isEmpty {
                note = engineNote
            }
            isPlaying = autoplay
        } catch {
            errorText = "Couldn't open “\(media.title)”: \(error.localizedDescription)"
            isPlaying = false
        }
    }

    private func prepareVideo(_ media: MediaItem, autoplay: Bool, startAt: Double) {
        let token = UUID()
        prepareToken = token
        preparing = true
        note = "Preparing “\(media.title)”…"
        Task.detached(priority: .userInitiated) { [weak self] in
            let prepared = await PlaybackTranscoder.prepare(media.url, kind: .video)
            DispatchQueue.main.async {
                guard let self, self.prepareToken == token, self.item?.id == media.id else { return }
                self.preparing = false
                guard let prepared else {
                    self.errorText = PlaybackTranscoder.failureMessage
                    self.note = ""
                    self.isPlaying = false
                    self.videoView.isPaused = true
                    return
                }
                self.note = prepared.transcoded ? "Converted for playback with FFmpeg" : ""
                self.startVideo(media, source: prepared.url, autoplay: autoplay, startAt: startAt)
            }
        }
    }

    private func startVideo(_ media: MediaItem, source: URL, autoplay: Bool, startAt: Double) {
        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        item.allowedAudioSpatializationFormats = settings.spatialAudio ? .monoStereoAndMultichannel : []
        item.preferredForwardBufferDuration = 1

        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attributes)
        output.requestNotificationOfMediaDataChange(withAdvanceInterval: 0.25)
        item.add(output)
        videoOutput = output

        let tap = VideoAudioTap(analyzer: spectrumAnalyzer)
        audioTap = tap

        player.replaceCurrentItem(with: item)
        player.volume = Float(volume)
        player.rate = autoplay ? Float(max(0.25, min(2, settings.speed))) : 0
        if startAt > 0.05 {
            player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
            position = startAt
        }
        videoView.isPaused = !autoplay
        renderer?.reset()

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first,
                  let processor = tap.makeTap() else { return }
            let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
            parameters.audioTapProcessor = processor
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            DispatchQueue.main.async {
                guard let self, self.player.currentItem === item else { return }
                item.audioMix = mix
            }
        }

        isPlaying = autoplay
        loadSpectrumMap(for: media, url: source)
    }

    private func loadSpectrumMap(for media: MediaItem, url: URL) {
        Task.detached(priority: .utility) { [weak self] in
            let map = await SpectrumScan.scan(url: url)
            DispatchQueue.main.async {
                guard let self, self.item?.id == media.id else { return }
                self.spectrumMap = map
            }
        }
    }

    // MARK: Frames

    private func currentFrames() -> [VideoFrame] {
        guard videoActive, let output = videoOutput, player.currentItem != nil else { return [] }
        let now = player.currentTime().seconds
        guard now.isFinite, now >= 0 else { return [] }

        var frames: [VideoFrame] = []
        let base = CMTime(seconds: now, preferredTimescale: 600)
        if let buffer = output.copyPixelBuffer(forItemTime: base, itemTimeForDisplay: nil) {
            frames.append(VideoFrame(buffer: buffer, time: now))
        }
        let ahead = now + frameInterval * 1.06
        let futureTime = CMTime(seconds: ahead, preferredTimescale: 600)
        if let buffer = output.copyPixelBuffer(forItemTime: futureTime, itemTimeForDisplay: nil) {
            frames.append(VideoFrame(buffer: buffer, time: ahead))
        }
        return frames
    }

    // MARK: Tick

    private func tick() {
        guard let item else { return }

        if item.kind == .audio, let sound, sound.isLoaded {
            if isPlaying || sound.isRunning {
                position = sound.currentPosition
            }
            publish(spectrumAnalyzer.analyze())
            if sound.isRunning == false, isPlaying, position >= max(0, duration - 0.08) {
                isPlaying = false
            }
        } else if item.kind == .video {
            let seconds = player.currentTime().seconds
            if seconds.isFinite {
                position = min(duration, max(0, seconds))
            }
            if !spectrumMap.isEmpty {
                let frame = max(0, min(spectrumMap.count - 1, Int(position * 30)))
                publish(spectrumMap[frame])
            } else {
                publish(spectrumAnalyzer.analyze())
            }
            upscaling = renderer?.scalerActive ?? false
            interpolating = renderer?.interpolating ?? false
            renderer?.update(options: renderOptions())
        }
    }

    private func publish(_ raw: [Float]) {
        var bands = raw
        if bands.count != 64 {
            bands = Array(raw.prefix(64))
            while bands.count < 64 { bands.append(0) }
        }
        let tilt = settings.spectrumTilt.factor
        let level = bands.reduce(0, +) / Float(bands.count)
        for index in bands.indices {
            bands[index] = min(1, bands[index] * tilt)
        }
        for index in peakBands.indices {
            peakBands[index] = max(bands[index], peakBands[index] - 0.014)
        }
        spectrum.bands = bands
        spectrum.peaks = peakBands
        spectrum.level = min(1, level * tilt)
        spectrum.live = isPlaying
    }

    private func renderOptions() -> RenderOptions {
        RenderOptions(
            upscale: thermalLimited ? .off : settings.upscale,
            interpolate: thermalLimited ? false : settings.interpolate,
            playing: isPlaying && videoActive,
            strength: settings.interpolationStrength,
            frameInterval: frameInterval
        )
    }

    private func handleEnd() {
        switch settings.loop {
        case .one:
            if let item { load(item, autoplay: true, startAt: 0) }
        case .all:
            next()
        case .off:
            isPlaying = false
            videoView.isPaused = true
            spectrum.live = false
            position = duration
        }
    }

    private func applyVolume() {
        player.volume = Float(volume)
        sound?.setVolume(volume)
    }
}

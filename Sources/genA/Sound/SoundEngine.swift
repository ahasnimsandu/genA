import AVFoundation
import Foundation
import QuartzCore

/// genA's sound engine for audio files.
///
/// player → timePitch → 10-band EQ → mixer → HRTF environment → main mixer
/// The environment node spatialises a mono feed, so the mixer downmixes the
/// file into one channel and the environment rebuilds a convincing stage.
final class SoundEngine {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let equalizer = AVAudioUnitEQ(numberOfBands: 10)
    private let mixer = AVAudioMixerNode()
    private let environment = AVAudioEnvironmentNode()

    private var analyzer: SpectrumAnalyzer?
    private var tapInstalled = false
    private var graphReady = false
    private var environmentAttached = false
    private var generation = 0
    private var positionBase: Double = 0
    private var hostStart: CFTimeInterval = 0
    private var rate: Double = 1
    private var resumeAfterRebuild = false

    private(set) var file: AVAudioFile?
    private(set) var duration: Double = 0
    private(set) var sampleRate: Double = 44100
    private(set) var isRunning = false
    private(set) var hrtfActive = false
    private(set) var note: String?

    var onFinished: (() -> Void)?

    private static let centers: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    init(analyzer: SpectrumAnalyzer) {
        self.analyzer = analyzer
        for (index, band) in equalizer.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = SoundEngine.centers[index]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        equalizer.bypass = true
    }

    var isLoaded: Bool { file != nil && graphReady }

    var currentPosition: Double {
        guard isRunning else { return positionBase }
        let elapsed = (CACurrentMediaTime() - hostStart) * rate
        return min(duration, positionBase + elapsed)
    }

    // MARK: Load

    func load(url: URL) throws {
        unload()
        let audioFile = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        file = audioFile
        sampleRate = audioFile.processingFormat.sampleRate
        duration = sampleRate > 0 ? Double(audioFile.length) / sampleRate : 0
        try buildGraph(format: audioFile.processingFormat)
        analyzer?.reset()
    }

    func unload() {
        generation += 1
        teardownTap()
        if engine.isRunning { engine.stop() }
        player.stop()
        for node in [player, timePitch, equalizer, mixer, environment] as [AVAudioNode] {
            if node.engine != nil { engine.detach(node) }
        }
        file = nil
        duration = 0
        graphReady = false
        isRunning = false
        hrtfActive = false
        environmentAttached = false
        positionBase = 0
    }

    private func buildGraph(format: AVAudioFormat) throws {
        engine.attach(player)
        engine.attach(timePitch)
        engine.attach(equalizer)
        engine.attach(mixer)

        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: equalizer, format: format)
        engine.connect(equalizer, to: mixer, format: format)

        attachEnvironment()

        engine.prepare()
        do {
            try engine.start()
        } catch {
            // Some multichannel layouts refuse the mono HRTF feed; fall back to
            // a direct stereo graph and keep playing rather than failing.
            if environmentAttached {
                engine.stop()
                engine.disconnectNodeOutput(mixer)
                engine.disconnectNodeOutput(environment)
                engine.detach(environment)
                environmentAttached = false
                hrtfActive = false
                engine.connect(mixer, to: engine.mainMixerNode, format: format)
                engine.prepare()
                try engine.start()
                note = "HRTF isn't available for this stream, so genA is rendering it across the stereo field."
            } else {
                note = error.localizedDescription
                throw error
            }
        }

        graphReady = true
        installTap()
    }

    private func attachEnvironment() {
        engine.attach(environment)
        environment.renderingAlgorithm = .HRTFHQ
        environment.outputType = .headphones
        environment.outputVolume = 1
        environment.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 2.0)
        environment.distanceAttenuationParameters.distanceAttenuationModel = .exponential
        environment.distanceAttenuationParameters.referenceDistance = 1.8
        environment.distanceAttenuationParameters.rolloffFactor = 1.2
        environment.distanceAttenuationParameters.maximumDistance = 30
        environment.reverbParameters.enable = true
        environment.reverbParameters.loadFactoryReverbPreset(.largeHall)
        environment.reverbParameters.level = 1.5

        let mono = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        if let mono {
            engine.connect(mixer, to: environment, format: mono)
        } else {
            engine.connect(mixer, to: environment, format: nil)
        }
        engine.connect(environment, to: engine.mainMixerNode, format: nil)
        environmentAttached = true
        hrtfActive = true
    }

    // MARK: Transport

    func play(from seconds: Double, rate: Double) {
        guard let file, graphReady else { return }
        self.rate = max(0.25, min(2.0, rate))
        timePitch.rate = Float(self.rate)
        generation += 1
        let token = generation

        player.stop()
        let target = max(0, min(seconds, duration))
        let frame = AVAudioFramePosition(target * sampleRate)
        let remaining = AVAudioFrameCount(max(0, file.length - frame))
        positionBase = target
        hostStart = CACurrentMediaTime()

        if remaining > 0 {
            player.scheduleSegment(file, startingFrame: frame, frameCount: remaining, at: nil) { [weak self] in
                DispatchQueue.main.async {
                    guard let self, self.generation == token, self.isRunning else { return }
                    self.isRunning = false
                    self.positionBase = self.duration
                    self.onFinished?()
                }
            }
        }
        player.play()
        isRunning = true
    }

    func pause() {
        guard isRunning else { return }
        positionBase = currentPosition
        player.pause()
        isRunning = false
        analyzer?.reset()
    }

    func resume() {
        guard graphReady, file != nil else { return }
        hostStart = CACurrentMediaTime()
        player.play()
        isRunning = true
    }

    func seek(to seconds: Double, playing: Bool) {
        guard let file else { return }
        generation += 1
        let target = max(0, min(seconds, duration))
        player.stop()
        let frame = AVAudioFramePosition(target * sampleRate)
        let remaining = AVAudioFrameCount(max(0, file.length - frame))
        positionBase = target
        hostStart = CACurrentMediaTime()
        if remaining > 0 {
            player.scheduleSegment(file, startingFrame: frame, frameCount: remaining, at: nil)
        }
        isRunning = playing
        if playing { player.play() }
        analyzer?.reset()
    }

    // MARK: Settings

    func apply(_ settings: Settings) {
        let trims = settings.spatialAudio ? settings.spatialProfile.trims : Array(repeating: 0, count: 10)
        for index in 0..<min(10, equalizer.bands.count) {
            let band = equalizer.bands[index]
            band.gain = Float(settings.eq[index] + trims[index])
            band.bypass = false
        }
        equalizer.globalGain = Float(settings.preamp)
        let flat = settings.eq.allSatisfy { abs($0) < 0.05 }
            && abs(settings.preamp) < 0.05
            && trims.allSatisfy { abs($0) < 0.05 }
        equalizer.bypass = flat

        rate = max(0.25, min(2.0, settings.speed))
        timePitch.rate = Float(rate)

        engine.mainMixerNode.outputVolume = Float(settings.preferredVolume)

        if environmentAttached {
            let on = settings.spatialAudio
            let intensity = max(0.0, min(1.5, settings.spatialStrength))
            environment.renderingAlgorithm = on ? .HRTFHQ : .equalPowerPanning
            environment.outputType = on ? .headphones : .auto

            let room = settings.spatialProfile.room
            environment.distanceAttenuationParameters.distanceAttenuationModel = .exponential
            environment.distanceAttenuationParameters.referenceDistance = Float(1.2 + room.distance * 0.8)
            environment.distanceAttenuationParameters.rolloffFactor = Float(settings.spatialProfile.rolloff * intensity)
            environment.distanceAttenuationParameters.maximumDistance = 30

            environment.reverbParameters.enable = on
            switch settings.spatialProfile {
            case .cinema: environment.reverbParameters.loadFactoryReverbPreset(.largeHall)
            case .studio: environment.reverbParameters.loadFactoryReverbPreset(.mediumRoom)
            case .ambience: environment.reverbParameters.loadFactoryReverbPreset(.mediumChamber)
            case .lateNight: environment.reverbParameters.loadFactoryReverbPreset(.smallRoom)
            }
            environment.reverbParameters.level = on ? Float(settings.spatialProfile.reverb * intensity * 0.1) : -40
            hrtfActive = on
        }
    }

    func setVolume(_ value: Double) {
        engine.mainMixerNode.outputVolume = Float(min(max(value, 0), 1))
    }

    // MARK: Spectrum tap

    private func installTap() {
        guard !tapInstalled, let analyzer else { return }
        let node = engine.mainMixerNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        node.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in
            analyzer.ingest(buffer)
        }
        tapInstalled = true
    }

    private func teardownTap() {
        guard tapInstalled else { return }
        engine.mainMixerNode.removeTap(onBus: 0)
        tapInstalled = false
    }
}

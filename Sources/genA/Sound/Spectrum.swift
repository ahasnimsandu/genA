import Accelerate
import AVFoundation
import Combine
import Foundation

final class SpectrumFeed: ObservableObject {
    @Published var bands: [Float] = Array(repeating: 0, count: 64)
    @Published var peaks: [Float] = Array(repeating: 0, count: 64)
    @Published var level: Float = 0
    @Published var live: Bool = false

    func clear() {
        bands = Array(repeating: 0, count: bands.count)
        peaks = Array(repeating: 0, count: peaks.count)
        level = 0
        live = false
    }
}

/// Real-time-safe FFT band analyser. Ingest can be called from an audio
/// render thread; `analyze()` runs on the main thread at display cadence.
final class SpectrumAnalyzer {
    let bandCount: Int
    private let fftSize = 1024
    private let log2n: vDSP_Length
    private var fftSetup: FFTSetup?
    private let window: [Float]

    private var timeDomain: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var magnitudes: [Float]

    private var ring: [Float]
    private var writeIndex = 0
    private var available = 0
    private var sampleRate: Double = 48000

    private var edges: [Int] = []
    private var smoothed: [Float]
    private let lock = NSLock()

    init(bandCount: Int = 64) {
        self.bandCount = max(8, bandCount)
        let exponent = round(log2(Double(fftSize)))
        log2n = vDSP_Length(exponent)
        fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))

        var hann = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&hann, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        window = hann

        timeDomain = [Float](repeating: 0, count: fftSize)
        real = [Float](repeating: 0, count: fftSize / 2)
        imag = [Float](repeating: 0, count: fftSize / 2)
        magnitudes = [Float](repeating: 0, count: fftSize / 2)
        ring = [Float](repeating: 0, count: fftSize * 4)
        smoothed = [Float](repeating: 0, count: self.bandCount)
        rebuildEdges()
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    // MARK: Ingest

    func ingest(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        guard frames > 0, let data = buffer.floatChannelData else { return }
        let channels = max(1, Int(buffer.format.channelCount))
        let rate = buffer.format.sampleRate

        lock.lock()
        sampleRate = rate
        let count = min(frames, ring.count)
        let start = frames - count
        for i in 0..<count {
            var sum: Float = 0
            for channel in 0..<channels {
                sum += data[channel][start + i]
            }
            ring[(writeIndex + i) % ring.count] = channels > 1 ? sum / Float(channels) : sum
        }
        writeIndex = (writeIndex + count) % ring.count
        available = min(ring.count, available + count)
        rebuildEdgesLocked()
        lock.unlock()
    }

    func ingest(list: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(list)
        guard !buffers.isEmpty, frames > 0 else { return }
        let first = buffers[0]
        let interleaved = first.mNumberChannels > 1
        let stride = interleaved ? Int(first.mNumberChannels) : 1
        guard let base = first.mData else { return }

        let usable = min(frames, Int(first.mDataByteSize) / 4)
        guard usable > 0 else { return }

        lock.lock()
        let floatPointer = base.assumingMemoryBound(to: Float.self)
        let maxCount = min(usable, ring.count)
        let start = usable - maxCount
        for i in 0..<maxCount {
            let sample = floatPointer[(start + i) * stride]
            ring[(writeIndex + i) % ring.count] = sample
        }
        writeIndex = (writeIndex + maxCount) % ring.count
        available = min(ring.count, available + maxCount)
        rebuildEdgesLocked()
        lock.unlock()
    }

    func ingest(samples: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        lock.lock()
        let writeCount = min(count, ring.count)
        let start = count - writeCount
        for i in 0..<writeCount {
            ring[(writeIndex + i) % ring.count] = samples[start + i]
        }
        writeIndex = (writeIndex + writeCount) % ring.count
        available = min(ring.count, available + writeCount)
        rebuildEdgesLocked()
        lock.unlock()
    }

    // MARK: Analysis

    func analyze() -> [Float] {
        lock.lock()
        let ready = available >= fftSize / 2
        if ready {
            let start = (writeIndex - fftSize + ring.count) % ring.count
            for i in 0..<fftSize {
                timeDomain[i] = ring[(start + i) % ring.count]
            }
        }
        let localEdges = edges
        lock.unlock()

        guard ready, localEdges.count == bandCount + 1, let fftSetup else {
            return smoothed
        }

        vDSP_vmul(timeDomain, 1, window, 1, &timeDomain, 1, vDSP_Length(fftSize))
        computeSpectrum(setup: fftSetup)

        for band in 0..<bandCount {
            let low = max(1, localEdges[band])
            let high = min(magnitudes.count, max(low + 1, localEdges[band + 1]))
            var peak: Float = 0
            var index = low
            while index < high {
                peak = max(peak, magnitudes[index])
                index += 1
            }
            let normalized = peak * 2 / Float(fftSize)
            let db = 20 * log10(max(normalized, 1e-7))
            let mapped = min(max((db + 70) / 64, 0), 1)
            let previous = smoothed[band]
            smoothed[band] = max(mapped, previous * 0.84)
        }

        return smoothed
    }

    var currentSampleRate: Double {
        lock.lock()
        defer { lock.unlock() }
        return sampleRate
    }

    func reset() {
        lock.lock()
        available = 0
        writeIndex = 0
        for i in smoothed.indices { smoothed[i] = 0 }
        lock.unlock()
    }

    private func computeSpectrum(setup: FFTSetup) {
        var split = DSPSplitComplex(realp: &real, imagp: &imag)
        timeDomain.withUnsafeBufferPointer { pointer in
            guard let base = pointer.baseAddress else { return }
            base.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) { complex in
                vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(fftSize / 2))
            }
        }
        vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(fftSize / 2))
    }

    private func rebuildEdges() {
        lock.lock()
        rebuildEdgesLocked()
        lock.unlock()
    }

    private func rebuildEdgesLocked() {
        let binWidth = sampleRate / Double(fftSize)
        let lowest = 32.0
        let highest = min(16000.0, sampleRate * 0.45)
        var result: [Int] = []
        result.reserveCapacity(bandCount + 1)
        for i in 0...bandCount {
            let fraction = Double(i) / Double(bandCount)
            let frequency = lowest * pow(highest / lowest, fraction)
            let bin = max(1, min(fftSize / 2 - 1, Int((frequency / binWidth).rounded())))
            result.append(bin)
        }
        for i in 1..<result.count where result[i] <= result[i - 1] {
            result[i] = result[i - 1] + 1
        }
        edges = result
    }
}

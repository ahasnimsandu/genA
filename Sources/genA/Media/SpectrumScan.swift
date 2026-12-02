import AVFoundation
import Foundation

/// Video sound already plays through AVPlayer, so genA scans the film's audio
/// track once, off the main thread, into a 30 fps spectrum map. The visualiser
/// then costs nothing while the film runs: one array lookup per frame.
enum SpectrumScan {
    private static let sampleRate: Double = 22050
    private static let hop = 735 // 30 frames per second at 22050 Hz

    static func scan(url: URL, maxFrames: Int = 18000) async -> [[Float]] {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return [] }
        guard let reader = try? AVAssetReader(asset: asset) else { return [] }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }

        let analyzer = SpectrumAnalyzer(bandCount: 64)
        var frames: [[Float]] = []
        frames.reserveCapacity(4096)
        var pending: [Float] = []
        pending.reserveCapacity(hop + 2048)

        while frames.count < maxFrames, let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var length = 0
            var pointer: UnsafeMutablePointer<Int8>?
            let status = CMBlockBufferGetDataPointer(
                block, atOffset: 0, lengthAtOffsetOut: nil,
                totalLengthOut: &length, dataPointerOut: &pointer
            )
            guard status == kCMBlockBufferNoErr, let pointer, length > 0 else { continue }

            let count = length / MemoryLayout<Int16>.size
            pointer.withMemoryRebound(to: Int16.self, capacity: count) { values in
                for index in 0..<count {
                    pending.append(Float(values[index]) / 32768.0)
                    if pending.count >= hop {
                        pending.withUnsafeBufferPointer { buffer in
                            if let base = buffer.baseAddress {
                                analyzer.ingest(samples: base, count: buffer.count)
                            }
                        }
                        frames.append(analyzer.analyze())
                        pending.removeAll(keepingCapacity: true)
                        if frames.count >= maxFrames { return }
                    }
                }
            }
        }
        reader.cancelReading()
        return frames
    }
}

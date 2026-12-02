import AVFoundation
import Foundation
import MediaToolbox

/// A post-effects audio tap on the video track. It never alters the samples:
/// it only mirrors them into the spectrum analyser so the visualiser is live
/// while a film is playing, with no second decode and no extra CPU graph.
final class VideoAudioTap {
    private let analyzer: SpectrumAnalyzer
    private var retained: MTAudioProcessingTap?

    init(analyzer: SpectrumAnalyzer) {
        self.analyzer = analyzer
    }

    func makeTap() -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(self).toOpaque(),
            init: { _, info, storage in
                storage.pointee = info
            },
            finalize: nil,
            prepare: nil,
            unprepare: nil,
            process: { tap, frames, _, list, framesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, frames, list, flagsOut, nil, framesOut)
                if status != noErr {
                    framesOut.pointee = 0
                    return
                }
                let storage = MTAudioProcessingTapGetStorage(tap)
                let processor = Unmanaged<VideoAudioTap>.fromOpaque(storage).takeUnretainedValue()
                processor.analyzer.ingest(list: list, frames: Int(framesOut.pointee))
            }
        )

        var created: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &created
        )
        guard status == noErr, let created else { return nil }
        retained = created
        return created
    }
}

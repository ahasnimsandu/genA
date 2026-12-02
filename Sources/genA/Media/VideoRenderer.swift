import CoreVideo
import Foundation
import Metal
import MetalFX
import MetalKit
import QuartzCore

struct VideoFrame {
    let buffer: CVPixelBuffer
    let time: Double
}

struct RenderOptions {
    var upscale: UpscaleMode = .auto
    var interpolate: Bool = true
    var playing: Bool = true
    var strength: Double = 1
    var frameInterval: Double = 1.0 / 24.0
}

private struct FitUniform { var fit: SIMD2<Float> }

private struct BlendUniform {
    var t: Float
    var strength: Float
    var texel: SIMD2<Float>
    var motion: SIMD2<Float>
}

private struct FlowUniform {
    var block: UInt32
    var width: UInt32
    var height: UInt32
    var pad: UInt32
}

/// genA's picture pipeline: zero-copy video textures → motion-compensated
/// retiming → MetalFX spatial reconstruction → aspect-fit present.
final class VideoRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let view: MTKView

    var frameSource: (() -> [VideoFrame])?
    var options = RenderOptions()
    var onStatus: ((String) -> Void)?

    private struct Slot {
        let texture: MTLTexture
        let time: Double
        let image: CVMetalTexture
    }

    private var textureCache: CVMetalTextureCache?
    private var presentPipeline: MTLRenderPipelineState?
    private var blendPipeline: MTLRenderPipelineState?
    private var lumaPipeline: MTLComputePipelineState?
    private var flowPipeline: MTLComputePipelineState?

    private var slotA: Slot?
    private var slotB: Slot?
    private var arrivalA: CFTimeInterval = 0

    private var blendTexture: MTLTexture?
    private var lumaA: MTLTexture?
    private var lumaB: MTLTexture?
    private var flowTexture: MTLTexture?
    private var flowKey = ""

    private var scaler: MTLFXSpatialScaler?
    private var scalerOutput: MTLTexture?
    private var scalerKey = ""

    private(set) var scalerActive = false
    private(set) var interpolating = false

    init(view: MTKView, device: MTLDevice) {
        self.view = view
        self.device = device
        guard let queue = device.makeCommandQueue() else {
            fatalError("genA requires a Metal command queue")
        }
        self.queue = queue
        super.init()

        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)

        view.delegate = self
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 120
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.autoResizeDrawable = true
        view.clearColor = MTLClearColorMake(0.055, 0.050, 0.045, 1)

        build()
    }

    private func build() {
        do {
            let library = try device.makeLibrary(source: Shaders.source, options: nil)

            let present = MTLRenderPipelineDescriptor()
            present.vertexFunction = library.makeFunction(name: "quadVertex")
            present.fragmentFunction = library.makeFunction(name: "presentFragment")
            present.colorAttachments[0].pixelFormat = .bgra8Unorm
            presentPipeline = try device.makeRenderPipelineState(descriptor: present)

            let blend = MTLRenderPipelineDescriptor()
            blend.vertexFunction = library.makeFunction(name: "quadVertex")
            blend.fragmentFunction = library.makeFunction(name: "blendFragment")
            blend.colorAttachments[0].pixelFormat = .bgra8Unorm
            blendPipeline = try device.makeRenderPipelineState(descriptor: blend)

            if let function = library.makeFunction(name: "lumaKernel") {
                lumaPipeline = try device.makeComputePipelineState(function: function)
            }
            if let function = library.makeFunction(name: "flowKernel") {
                flowPipeline = try device.makeComputePipelineState(function: function)
            }
        } catch {
            onStatus?("Metal pipeline unavailable: \(error.localizedDescription)")
        }
    }

    func update(options newOptions: RenderOptions) {
        options = newOptions
    }

    func reset() {
        slotA = nil
        slotB = nil
        blendTexture = nil
        lumaA = nil
        lumaB = nil
        flowTexture = nil
        flowKey = ""
        scalerKey = ""
        scalerActive = false
        interpolating = false
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        scalerKey = ""
        flowKey = ""
    }

    func draw(in view: MTKView) {
        autoreleasepool { render(in: view) }
    }

    // MARK: Frame intake

    private func makeSlot(_ frame: VideoFrame) -> Slot? {
        guard let textureCache else { return nil }
        let width = CVPixelBufferGetWidth(frame.buffer)
        let height = CVPixelBufferGetHeight(frame.buffer)
        guard width > 1, height > 1 else { return nil }
        var image: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, textureCache, frame.buffer, nil,
            .bgra8Unorm, width, height, 0, &image
        )
        guard status == kCVReturnSuccess,
              let image,
              let texture = CVMetalTextureGetTexture(image) else { return nil }
        return Slot(texture: texture, time: frame.time, image: image)
    }

    private func ingest(_ frames: [VideoFrame]) {
        guard let first = frames.first else { return }
        if slotA?.time != first.time {
            if let b = slotB, b.time == first.time {
                slotA = b
            } else if let fresh = makeSlot(first) {
                slotA = fresh
            }
            arrivalA = CACurrentMediaTime()
            flowKey = ""
        }
        if frames.count > 1, let second = frames.dropFirst().first, slotB?.time != second.time {
            if let fresh = makeSlot(second) {
                slotB = fresh
                flowKey = ""
            }
        }
        if let a = slotA, let b = slotB, b.time <= a.time {
            slotB = nil
            flowKey = ""
        }
    }

    // MARK: Pipeline helpers

    private func fitScale(content: CGSize, into drawable: CGSize) -> (width: CGFloat, height: CGFloat) {
        guard content.width > 0, content.height > 0, drawable.width > 0, drawable.height > 0 else {
            return (1, 1)
        }
        let contentAspect = content.width / content.height
        let drawableAspect = drawable.width / drawable.height
        if contentAspect > drawableAspect {
            return (1, drawableAspect / contentAspect)
        }
        return (contentAspect / drawableAspect, 1)
    }

    private func ensureBlendTexture(width: Int, height: Int) {
        if blendTexture?.width == width, blendTexture?.height == height { return }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        blendTexture = device.makeTexture(descriptor: descriptor)
    }

    private func makeLuma(width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    private func makeFlowTexture(width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rg16Float, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    private func prepareFlow(current: Slot, next: Slot, commandBuffer: MTLCommandBuffer) {
        guard let lumaPipeline, let flowPipeline else { return }
        let key = "\(current.time)-\(next.time)-\(current.texture.width)"
        guard flowKey != key else { return }

        let lumaWidth = max(48, current.texture.width / 4)
        let lumaHeight = max(48, current.texture.height / 4)
        if lumaA?.width != lumaWidth || lumaA?.height != lumaHeight {
            lumaA = makeLuma(width: lumaWidth, height: lumaHeight)
            lumaB = makeLuma(width: lumaWidth, height: lumaHeight)
        }
        let block = 8
        let blockColumns = max(1, lumaWidth / block)
        let blockRows = max(1, lumaHeight / block)
        if flowTexture?.width != blockColumns || flowTexture?.height != blockRows {
            flowTexture = makeFlowTexture(width: blockColumns, height: blockRows)
        }
        guard let lumaA, let lumaB, let flowTexture,
              let encoder = commandBuffer.makeComputeCommandEncoder() else { return }

        encoder.label = "genA motion field"
        let lumaSize = MTLSize(width: lumaWidth, height: lumaHeight, depth: 1)
        let lumaGroup = MTLSize(width: 16, height: 16, depth: 1)

        encoder.setComputePipelineState(lumaPipeline)
        encoder.setTexture(current.texture, index: 0)
        encoder.setTexture(lumaA, index: 1)
        encoder.dispatchThreads(lumaSize, threadsPerThreadgroup: lumaGroup)

        encoder.setTexture(next.texture, index: 0)
        encoder.setTexture(lumaB, index: 1)
        encoder.dispatchThreads(lumaSize, threadsPerThreadgroup: lumaGroup)

        encoder.setComputePipelineState(flowPipeline)
        encoder.setTexture(lumaA, index: 0)
        encoder.setTexture(lumaB, index: 1)
        encoder.setTexture(flowTexture, index: 2)
        var uniform = FlowUniform(block: UInt32(block),
                                  width: UInt32(lumaWidth),
                                  height: UInt32(lumaHeight),
                                  pad: 0)
        encoder.setBytes(&uniform, length: MemoryLayout<FlowUniform>.stride, index: 0)
        encoder.dispatchThreads(MTLSize(width: blockColumns, height: blockRows, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()

        flowKey = key
    }

    private func blendedFrame(current: Slot, next: Slot, phase: Float,
                              commandBuffer: MTLCommandBuffer) -> MTLTexture? {
        guard let blendPipeline else { return nil }
        let width = current.texture.width
        let height = current.texture.height
        ensureBlendTexture(width: width, height: height)
        guard let blendTexture else { return nil }

        if options.interpolate {
            prepareFlow(current: current, next: next, commandBuffer: commandBuffer)
        }
        guard let flowTexture else { return nil }

        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = blendTexture
        descriptor.colorAttachments[0].loadAction = .dontCare
        descriptor.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return nil }
        encoder.label = "genA retime"
        encoder.setRenderPipelineState(blendPipeline)
        var fit = FitUniform(fit: SIMD2<Float>(1, 1))
        encoder.setVertexBytes(&fit, length: MemoryLayout<FitUniform>.stride, index: 0)
        var uniform = BlendUniform(
            t: phase,
            strength: Float(min(max(options.strength, 0), 1)),
            texel: SIMD2<Float>(1 / Float(width), 1 / Float(height)),
            motion: SIMD2<Float>(4 / Float(width), 4 / Float(height))
        )
        encoder.setFragmentBytes(&uniform, length: MemoryLayout<BlendUniform>.stride, index: 0)
        encoder.setFragmentTexture(current.texture, index: 0)
        encoder.setFragmentTexture(next.texture, index: 1)
        encoder.setFragmentTexture(flowTexture, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()

        interpolating = phase > 0.02
        return blendTexture
    }

    private func upscaled(source: MTLTexture, drawableSize: CGSize,
                          commandBuffer: MTLCommandBuffer) -> MTLTexture? {
        guard options.upscale != .off else {
            scalerActive = false
            return nil
        }
        guard MTLFXSpatialScalerDescriptor.supportsDevice(device),
              source.usage.contains(.shaderRead) else { return nil }

        let contentWidth = CGFloat(source.width)
        let contentHeight = CGFloat(source.height)
        let want = max(drawableSize.width / contentWidth, drawableSize.height / contentHeight)

        var factor: CGFloat
        switch options.upscale {
        case .off:
            return nil
        case .auto:
            factor = min(2, max(1, want))
        case .maximum:
            factor = 2
        }
        factor = max(1, min(2, factor))
        if options.upscale == .auto, factor < 1.02 {
            scalerActive = false
            return nil
        }

        let outputWidth = Int((contentWidth * factor).rounded())
        let outputHeight = Int((contentHeight * factor).rounded())
        let key = "\(source.width)x\(source.height)-\(outputWidth)x\(outputHeight)-\(options.upscale.rawValue)"

        if scalerKey != key || scaler == nil || scalerOutput?.width != outputWidth {
            let descriptor = MTLFXSpatialScalerDescriptor()
            descriptor.inputWidth = source.width
            descriptor.inputHeight = source.height
            descriptor.outputWidth = outputWidth
            descriptor.outputHeight = outputHeight
            descriptor.colorTextureFormat = source.pixelFormat
            descriptor.outputTextureFormat = .bgra8Unorm
            descriptor.colorProcessingMode = .perceptual
            guard let created = descriptor.makeSpatialScaler(device: device) else {
                scalerActive = false
                onStatus?("MetalFX spatial scaler unavailable for this format")
                return nil
            }
            let outputDescriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: outputWidth, height: outputHeight, mipmapped: false
            )
            outputDescriptor.usage = created.outputTextureUsage.union(.shaderRead)
            outputDescriptor.storageMode = .private
            guard let output = device.makeTexture(descriptor: outputDescriptor) else { return nil }
            scaler = created
            scalerOutput = output
            scalerKey = key
        }

        guard let scaler, let scalerOutput else { return nil }
        scaler.colorTexture = source
        scaler.inputContentWidth = source.width
        scaler.inputContentHeight = source.height
        scaler.outputTexture = scalerOutput
        scaler.encode(commandBuffer: commandBuffer)
        scalerActive = true
        return scalerOutput
    }

    // MARK: Render

    private func render(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let descriptor = view.currentRenderPassDescriptor,
              let commandBuffer = queue.makeCommandBuffer() else { return }

        ingest(frameSource?() ?? [])

        guard let current = slotA, let presentPipeline else {
            let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor)
            encoder?.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
            return
        }

        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store

        let drawableSize = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        let fit = fitScale(content: CGSize(width: current.texture.width, height: current.texture.height),
                           into: drawableSize)

        var phase: Float = 0
        if options.interpolate, options.playing, let next = slotB, next.time > current.time {
            let elapsed = CACurrentMediaTime() - arrivalA
            let span = max(0.001, next.time - current.time)
            phase = Float(min(max(elapsed / span, 0), 1))
        }

        var source = current.texture
        if phase > 0.01, let next = slotB,
           let blended = blendedFrame(current: current, next: next, phase: phase, commandBuffer: commandBuffer) {
            source = blended
        }

        if let upscaled = upscaled(source: source, drawableSize: drawableSize, commandBuffer: commandBuffer) {
            source = upscaled
        }

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            commandBuffer.present(drawable)
            commandBuffer.commit()
            return
        }
        encoder.label = "genA present"
        encoder.setRenderPipelineState(presentPipeline)
        var uniform = FitUniform(fit: SIMD2<Float>(Float(fit.width), Float(fit.height)))
        encoder.setVertexBytes(&uniform, length: MemoryLayout<FitUniform>.stride, index: 0)
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

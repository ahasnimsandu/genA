import AppKit
import SwiftUI

struct BackdropView: View {
    var theme: Theme
    var palette: MediaPalette
    var style: BackdropStyle
    var animate: Bool
    var cover: NSImage?

    var body: some View {
        ZStack {
            theme.canvas
            switch style {
            case .paper:
                grain
            case .aurora:
                aurora
                grain.opacity(0.6)
            case .bloom:
                bloom
                grain.opacity(0.5)
            case .cover:
                coverLayer
            }
        }
        .ignoresSafeArea()
    }

    private var grain: some View {
        Image(nsImage: NoiseTexture.image)
            .resizable(resizingMode: .tile)
            .opacity(theme.dark ? 0.05 : 0.035)
            .blendMode(.overlay)
            .allowsHitTesting(false)
    }

    private var aurora: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !animate)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack {
                    RadialGradient(
                        colors: [Color(hex: palette.primary).opacity(theme.dark ? 0.32 : 0.24), .clear],
                        center: UnitPoint(x: 0.32 + 0.05 * sin(time / 9), y: 0.26 + 0.04 * cos(time / 11)),
                        startRadius: 0,
                        endRadius: width * 0.62
                    )
                    RadialGradient(
                        colors: [Color(hex: palette.glow).opacity(theme.dark ? 0.16 : 0.45), .clear],
                        center: UnitPoint(x: 0.74 + 0.04 * cos(time / 12), y: 0.64 + 0.03 * sin(time / 8)),
                        startRadius: 0,
                        endRadius: width * 0.52
                    )
                    RadialGradient(
                        colors: [Color(hex: palette.secondary).opacity(theme.dark ? 0.16 : 0.11), .clear],
                        center: UnitPoint(x: 0.16, y: 0.86),
                        startRadius: 0,
                        endRadius: width * 0.44
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var bloom: some View {
        GeometryReader { geometry in
            RadialGradient(
                colors: [Color(hex: palette.primary).opacity(theme.dark ? 0.28 : 0.16), .clear],
                center: UnitPoint(x: 0.55, y: 0.45),
                startRadius: 0,
                endRadius: geometry.size.width * 0.55
            )
        }
        .allowsHitTesting(false)
    }

    private var coverLayer: some View {
        ZStack {
            if let cover {
                Image(nsImage: cover)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 70)
                    .opacity(theme.dark ? 0.38 : 0.26)
            }
            theme.canvas.opacity(0.55)
        }
        .allowsHitTesting(false)
    }
}

enum NoiseTexture {
    static let image: NSImage = {
        let size = 220
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return NSImage(size: NSSize(width: size, height: size))
        }
        context.setFillColor(NSColor.white.withAlphaComponent(1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
        }
        for _ in 0..<7000 {
            let x = next() * Double(size)
            let y = next() * Double(size)
            let alpha = 0.02 + next() * 0.10
            context.setFillColor(NSColor.black.withAlphaComponent(alpha).cgColor)
            context.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
        guard let cgImage = context.makeImage() else {
            return NSImage(size: NSSize(width: size, height: size))
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }()
}

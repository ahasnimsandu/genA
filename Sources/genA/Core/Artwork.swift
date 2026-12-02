import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// Decoded-artwork cache so list rows and the stage never re-decode JPEG data per frame.
final class ArtworkCache {
    static let shared = ArtworkCache()
    private let cache = NSCache<NSData, NSImage>()

    private init() {
        cache.countLimit = 180
    }

    func image(for data: Data?) -> NSImage? {
        guard let data, !data.isEmpty else { return nil }
        let key = data as NSData
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = NSImage(data: data) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    func image(for item: MediaItem?) -> NSImage? {
        guard let item else { return nil }
        return image(for: item.artwork)
    }
}

/// Turns a still image into a four-colour palette that keeps genA's warmth.
enum PaletteEngine {
    private static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any
    ])

    static func palette(title: String, image: CGImage?) -> MediaPalette {
        guard let image else { return fallback(title: title) }
        let ci = CIImage(cgImage: image)

        var average = [UInt8](repeating: 0, count: 4)
        if let extent = Optional(ci.extent), extent.width > 1, extent.height > 1 {
            let filter = CIFilter.areaAverage()
            filter.inputImage = ci
            filter.extent = ci.extent
            if let out = filter.outputImage {
                context.render(out, toBitmap: &average, rowBytes: 4,
                               bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                               format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            }
        }

        var vivid = vividPixel(of: ci) ?? (
            Double(average[0]) / 255,
            Double(average[1]) / 255,
            Double(average[2]) / 255
        )
        if vivid.0 < 0.04 && vivid.1 < 0.04 && vivid.2 < 0.04 {
            vivid = (0.85, 0.47, 0.34)
        }

        var primary = NSColor(srgbRed: vivid.0, green: vivid.1, blue: vivid.2, alpha: 1)
        primary = warmShift(primary, saturation: 0.52, brightness: 0.66)

        let secondary = warmShift(primary, saturation: 0.46, brightness: 0.44)
        let glow = warmShift(primary, saturation: 0.26, brightness: 0.90)
        let deep = warmShift(primary, saturation: 0.55, brightness: 0.16)

        return MediaPalette(primary: primary.hexString,
                            secondary: secondary.hexString,
                            glow: glow.hexString,
                            deep: deep.hexString)
    }

    static func fallback(title: String) -> MediaPalette {
        var hash: UInt64 = 5381
        for scalar in title.unicodeScalars { hash = (hash &* 33) &+ UInt64(scalar.value) }
        let hue = Double(hash % 36) / 36.0            // warm half of the wheel
        let base = NSColor(hue: hue, saturation: 0.52, brightness: 0.66, alpha: 1)
        let secondary = NSColor(hue: hue, saturation: 0.46, brightness: 0.44, alpha: 1)
        let glow = NSColor(hue: hue, saturation: 0.24, brightness: 0.92, alpha: 1)
        let deep = NSColor(hue: hue, saturation: 0.50, brightness: 0.15, alpha: 1)
        return MediaPalette(primary: base.hexString,
                            secondary: secondary.hexString,
                            glow: glow.hexString,
                            deep: deep.hexString)
    }

    private static func vividPixel(of ci: CIImage) -> (Double, Double, Double)? {
        let size = 6
        let scale = CGAffineTransform(scaleX: CGFloat(size) / ci.extent.width,
                                      y: CGFloat(size) / ci.extent.height)
        let tiny = ci.transformed(by: scale).cropped(to: CGRect(x: 0, y: 0, width: size, height: size))
        var buffer = [UInt8](repeating: 0, count: size * size * 4)
        context.render(tiny, toBitmap: &buffer, rowBytes: size * 4,
                       bounds: CGRect(x: 0, y: 0, width: size, height: size),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var best: (Double, Double, Double) = (0, 0, 0)
        var bestScore = -1.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let r = Double(buffer[i]) / 255
            let g = Double(buffer[i + 1]) / 255
            let b = Double(buffer[i + 2]) / 255
            let c = NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
            let score = Double(c.saturationComponent) * 0.7 + Double(c.brightnessComponent) * 0.3
            if score > bestScore {
                bestScore = score
                best = (r, g, b)
            }
        }
        return bestScore > 0 ? best : nil
    }

    private static func warmShift(_ color: NSColor, saturation: Double, brightness: Double) -> NSColor {
        guard let srgb = color.usingColorSpace(.sRGB) else { return color }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        srgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        // Pull the hue gently toward the terracotta arc so every palette feels like genA.
        var degrees = Double(h) * 360
        if degrees > 200 && degrees < 330 { degrees = 22 }
        if degrees > 330 { degrees = 30 }
        let hue = CGFloat(degrees / 360)
        return NSColor(hue: hue,
                       saturation: CGFloat(saturation * 0.55 + Double(s) * 0.45),
                       brightness: CGFloat(brightness),
                       alpha: 1)
    }
}

enum ImageTools {
    /// Downscale + JPEG-encode artwork so the library file stays small.
    static func jpeg(from image: CGImage, maxDimension: CGFloat = 1000, quality: Double = 0.82) -> Data? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let longest = max(width, height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: max(1, width * scale), height: max(1, height * scale))

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil,
                                  width: Int(target.width),
                                  height: Int(target.height),
                                  bitsPerComponent: 8,
                                  bytesPerRow: 0,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(origin: .zero, size: target))
        guard let scaled = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: scaled)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}

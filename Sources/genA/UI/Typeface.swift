import SwiftUI

/// genA Display — a custom drawn face for this app only.
///
/// The letterforms are high-contrast Grotesque outlines on a 1000-unit em:
/// the two-storey `g` with its long tail, the open `e`, a shoulder `n`, and
/// tabular geometric numerals used by the transport clock. Every glyph is
/// stored as stroked skeleton curves and rendered through Catmull–Rom so it
/// stays crisp at any size without shipping a font binary.
struct InkStroke {
    var points: [CGPoint]
    var width: CGFloat
    var closed: Bool
    var smooth: Bool

    init(_ points: [CGPoint], width: CGFloat, closed: Bool = false, smooth: Bool = true) {
        self.points = points
        self.width = width
        self.closed = closed
        self.smooth = smooth
    }
}

struct InkGlyph {
    var advance: CGFloat
    var strokes: [InkStroke]
}

struct InkRun {
    let text: String
    let color: Color
}

enum InkFace {
    static let em: CGFloat = 1000

    // MARK: - Geometry helpers

    static func arc(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat,
                    from: CGFloat, to: CGFloat, steps: Int = 48) -> [CGPoint] {
        var points: [CGPoint] = []
        points.reserveCapacity(steps + 1)
        for index in 0...steps {
            let fraction = CGFloat(index) / CGFloat(steps)
            let degrees = from + (to - from) * fraction
            let radians = degrees * .pi / 180
            points.append(CGPoint(x: cx + rx * cos(radians), y: cy + ry * sin(radians)))
        }
        return points
    }

    static func dot(_ x: CGFloat, _ y: CGFloat, size: CGFloat = 56) -> InkStroke {
        InkStroke(arc(cx: x, cy: y, rx: 1, ry: 1, from: 0, to: 360, steps: 20),
                  width: size, closed: true)
    }

    private static func outline(_ points: [CGPoint], smooth: Bool, closed: Bool) -> Path {
        var path = Path()
        guard points.count > 1 else { return path }
        path.move(to: points[0])
        if !smooth {
            for point in points.dropFirst() { path.addLine(to: point) }
            if closed { path.closeSubpath() }
            return path
        }
        if closed {
            let count = points.count
            for index in 0..<count {
                let p0 = points[(index - 1 + count) % count]
                let p1 = points[index]
                let p2 = points[(index + 1) % count]
                let p3 = points[(index + 2) % count]
                let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
                let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
                path.addCurve(to: p2, control1: c1, control2: c2)
            }
            path.closeSubpath()
            return path
        }
        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(index + 2, points.count - 1)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }

    // MARK: - Plain letters and numerals

    static let g = InkGlyph(advance: 600, strokes: [
        InkStroke(arc(cx: 300, cy: 520, rx: 193, ry: 189, from: 0, to: 360), width: 74, closed: true),
        InkStroke([CGPoint(x: 497, y: 338), CGPoint(x: 497, y: 790)], width: 74, smooth: false),
        InkStroke([CGPoint(x: 497, y: 776), CGPoint(x: 468, y: 846), CGPoint(x: 388, y: 888), CGPoint(x: 300, y: 874)], width: 74)
    ])

    static let e = InkGlyph(advance: 590, strokes: [
        InkStroke([CGPoint(x: 118, y: 520), CGPoint(x: 500, y: 520)], width: 62, smooth: false),
        InkStroke(arc(cx: 308, cy: 520, rx: 196, ry: 196, from: 0, to: -296), width: 74)
    ])

    static let n = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 106, y: 322), CGPoint(x: 106, y: 700)], width: 74, smooth: false),
        InkStroke([CGPoint(x: 106, y: 468), CGPoint(x: 186, y: 366), CGPoint(x: 296, y: 330), CGPoint(x: 418, y: 364), CGPoint(x: 494, y: 452)], width: 74),
        InkStroke([CGPoint(x: 494, y: 452), CGPoint(x: 494, y: 700)], width: 74, smooth: false)
    ])

    static let A = InkGlyph(advance: 620, strokes: [
        InkStroke([CGPoint(x: 72, y: 700), CGPoint(x: 300, y: 92)], width: 88, smooth: false),
        InkStroke([CGPoint(x: 300, y: 92), CGPoint(x: 528, y: 700)], width: 88, smooth: false),
        InkStroke([CGPoint(x: 168, y: 468), CGPoint(x: 432, y: 468)], width: 46, smooth: false)
    ])

    static let zero = InkGlyph(advance: 600, strokes: [
        InkStroke(arc(cx: 310, cy: 392, rx: 206, ry: 304, from: 0, to: 360), width: 70, closed: true)
    ])

    static let one = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 178, y: 214), CGPoint(x: 314, y: 94)], width: 66, smooth: false),
        InkStroke([CGPoint(x: 314, y: 94), CGPoint(x: 314, y: 700)], width: 80, smooth: false),
        InkStroke([CGPoint(x: 186, y: 700), CGPoint(x: 454, y: 700)], width: 52, smooth: false)
    ])

    static let two = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 96, y: 232), CGPoint(x: 128, y: 140), CGPoint(x: 232, y: 88), CGPoint(x: 360, y: 92), CGPoint(x: 450, y: 158), CGPoint(x: 466, y: 258), CGPoint(x: 428, y: 360), CGPoint(x: 108, y: 700)], width: 72),
        InkStroke([CGPoint(x: 108, y: 700), CGPoint(x: 520, y: 700)], width: 68, smooth: false)
    ])

    static let three = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 110, y: 168), CGPoint(x: 186, y: 100), CGPoint(x: 316, y: 88), CGPoint(x: 424, y: 136), CGPoint(x: 446, y: 226), CGPoint(x: 402, y: 306), CGPoint(x: 304, y: 344)], width: 72),
        InkStroke([CGPoint(x: 304, y: 344), CGPoint(x: 420, y: 386), CGPoint(x: 460, y: 484), CGPoint(x: 428, y: 612), CGPoint(x: 318, y: 686), CGPoint(x: 178, y: 678), CGPoint(x: 104, y: 606)], width: 72)
    ])

    static let four = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 430, y: 94), CGPoint(x: 430, y: 700)], width: 78, smooth: false),
        InkStroke([CGPoint(x: 430, y: 94), CGPoint(x: 112, y: 508)], width: 70, smooth: false),
        InkStroke([CGPoint(x: 112, y: 508), CGPoint(x: 558, y: 508)], width: 66, smooth: false)
    ])

    static let five = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 110, y: 96), CGPoint(x: 486, y: 96)], width: 70, smooth: false),
        InkStroke([CGPoint(x: 110, y: 96), CGPoint(x: 110, y: 346)], width: 70, smooth: false),
        InkStroke([CGPoint(x: 110, y: 346), CGPoint(x: 298, y: 318), CGPoint(x: 450, y: 384), CGPoint(x: 472, y: 520), CGPoint(x: 422, y: 644), CGPoint(x: 292, y: 694), CGPoint(x: 124, y: 672)], width: 72)
    ])

    static let six = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 306, y: 92), CGPoint(x: 208, y: 176), CGPoint(x: 126, y: 330), CGPoint(x: 112, y: 452)], width: 74),
        InkStroke(arc(cx: 306, cy: 516, rx: 198, ry: 198, from: 0, to: 360), width: 74, closed: true)
    ])

    static let seven = InkGlyph(advance: 600, strokes: [
        InkStroke([CGPoint(x: 92, y: 96), CGPoint(x: 542, y: 96)], width: 72, smooth: false),
        InkStroke([CGPoint(x: 542, y: 96), CGPoint(x: 268, y: 700)], width: 76, smooth: false)
    ])

    static let eight = InkGlyph(advance: 600, strokes: [
        InkStroke(arc(cx: 310, cy: 254, rx: 174, ry: 170, from: 0, to: 360), width: 70, closed: true),
        InkStroke(arc(cx: 310, cy: 540, rx: 206, ry: 186, from: 0, to: 360), width: 70, closed: true)
    ])

    static let nine = InkGlyph(advance: 600, strokes: [
        InkStroke(arc(cx: 310, cy: 294, rx: 194, ry: 194, from: 0, to: 360), width: 74, closed: true),
        InkStroke([CGPoint(x: 504, y: 294), CGPoint(x: 506, y: 470), CGPoint(x: 428, y: 624), CGPoint(x: 298, y: 700)], width: 74)
    ])

    static let colon = InkGlyph(advance: 300, strokes: [
        dot(300, 424),
        dot(300, 650)
    ])

    static let space = InkGlyph(advance: 280, strokes: [])

    // MARK: - Layout

    static func glyph(_ character: Character) -> InkGlyph? {
        switch character {
        case "g": return g
        case "e": return e
        case "n": return n
        case "A": return A
        case "0": return zero
        case "1": return one
        case "2": return two
        case "3": return three
        case "4": return four
        case "5": return five
        case "6": return six
        case "7": return seven
        case "8": return eight
        case "9": return nine
        case ":": return colon
        case " ": return space
        default: return nil
        }
    }

    struct Composition {
        var pieces: [(path: Path, color: Color)]
        var bounds: CGRect
    }

    /// Layout the runs on a shared baseline, then crop to the ink bounds so
    /// the view around the wordmark is optical rather than mathematical.
    static func compose(_ runs: [InkRun], size: CGFloat, tracking: CGFloat = 0) -> Composition {
        let scale = size / em
        var pieces: [(path: Path, color: Color)] = []
        var union: CGRect = .null
        var pen: CGFloat = 0

        for run in runs {
            var runPath = Path()
            for character in run.text {
                guard let glyph = glyph(character) else { continue }
                for stroke in glyph.strokes {
                    let moved = stroke.points.map { point in
                        CGPoint(x: pen + point.x * scale, y: point.y * scale)
                    }
                    let skeleton = outline(moved, smooth: stroke.smooth, closed: stroke.closed)
                    let filled = skeleton.strokedPath(
                        StrokeStyle(lineWidth: stroke.width * scale, lineCap: .round, lineJoin: .round)
                    )
                    runPath.addPath(filled)
                }
                pen += (glyph.advance + tracking * em) * scale
            }
            if !runPath.isEmpty {
                pieces.append((runPath, run.color))
                union = union.union(runPath.boundingRect)
            }
        }

        if union.isNull || union.isEmpty {
            union = CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        return Composition(pieces: pieces, bounds: union)
    }
}

/// Tight, cropped vector type. Never falls back to a system font: any glyph
/// this face does not carry is simply skipped, which is why it is only used
/// for the logotype and the transport clock.
struct InkText: View {
    var runs: [InkRun]
    var size: CGFloat
    var tracking: CGFloat = 0

    init(_ text: String, size: CGFloat, color: Color, tracking: CGFloat = 0) {
        self.runs = [InkRun(text: text, color: color)]
        self.size = size
        self.tracking = tracking
    }

    init(runs: [InkRun], size: CGFloat, tracking: CGFloat = 0) {
        self.runs = runs
        self.size = size
        self.tracking = tracking
    }

    var body: some View {
        let composition = InkFace.compose(runs, size: size, tracking: tracking)
        Canvas { context, _ in
            context.translateBy(x: -composition.bounds.minX, y: -composition.bounds.minY)
            for piece in composition.pieces {
                context.fill(piece.path, with: .color(piece.color))
            }
        }
        .frame(width: max(1, composition.bounds.width), height: max(1, composition.bounds.height))
        .allowsHitTesting(false)
    }
}

struct Wordmark: View {
    var size: CGFloat = 34
    var ink: Color
    var accent: Color
    var tracking: CGFloat = 0.012

    var body: some View {
        InkText(runs: [
            InkRun(text: "gen", color: ink),
            InkRun(text: "A", color: accent)
        ], size: size, tracking: tracking)
    }
}

struct ClockText: View {
    var text: String
    var size: CGFloat = 34
    var color: Color
    var tracking: CGFloat = 0.02

    var body: some View {
        InkText(text, size: size, color: color, tracking: tracking)
    }
}

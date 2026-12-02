import MetalKit
import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var metadata: MetadataStore
    @ObservedObject var engine: MediaEngine

    var body: some View {
        let theme = app.theme
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 8)
                stage(geometry, theme: theme)
                meta(theme)
                    .padding(.top, 24)
                if app.settings.visualizer != .off {
                    VisualizerView(feed: engine.spectrum,
                                   style: app.settings.visualizer,
                                   accent: theme.accent,
                                   ink: theme.ink,
                                   dark: theme.dark)
                        .frame(height: 52)
                        .frame(maxWidth: 640)
                        .padding(.horizontal, 32)
                        .padding(.top, 18)
                }
                Spacer(minLength: 8)
                TransportView(engine: engine)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 20)
        }
    }

    private func stage(_ geometry: GeometryProxy, theme: Theme) -> some View {
        let item = engine.item
        let aspect: CGFloat = {
            guard let item else { return 1 }
            return item.kind == .video ? min(max(item.aspect, 0.6), 2.6) : 1
        }()
        let maxWidth = min(geometry.size.width * 0.62, 660)
        let maxHeight = (geometry.size.height - 250) * 0.72
        let width = max(140, min(maxWidth, maxHeight * aspect))
        let height = width / aspect

        return ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(hex: item?.palette.primary ?? "#D97757").opacity(theme.dark ? 0.30 : 0.18))
                .frame(width: width + 60, height: height + 60)
                .blur(radius: 46)

            Group {
                if let item, item.kind == .video {
                    VideoSurface(engine: engine)
                        .frame(width: width, height: height)
                        .background(Color.black)
                } else {
                    ArtworkView(item: item, corner: 14, override: metadata.poster(for: item))
                        .frame(width: width, height: height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 1)
            )
            .overlay {
                if let item, item.kind == .video, !engine.preparing {
                    PlaybackInputSurface(
                        onScroll: { dx, dy in
                            if abs(dx) > abs(dy) {
                                engine.skip(by: Double(dx) * 0.12)
                            } else if abs(dy) > 0.01 {
                                engine.volume = min(1, max(0, engine.volume + Double(dy) * 0.003))
                            }
                        },
                        onDoubleClick: { app.toggleFullScreen() }
                    )
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .overlay {
                if engine.preparing {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black.opacity(0.62))
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.large)
                                .tint(.white)
                            Text("Preparing \(engine.item.map { metadata.displayTitle($0) } ?? "media")…")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white)
                                .lineLimit(1)
                            Text("Converting this format for playback")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.white.opacity(0.65))
                        }
                        .padding(18)
                    }
                }
            }
            .shadow(color: theme.shadow, radius: 30, x: 0, y: 18)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.9), value: engine.item?.id)
    }

    private func meta(_ theme: Theme) -> some View {
        VStack(spacing: 9) {
            Text(engine.item.map { metadata.displayTitle($0) } ?? "")
                .font(.system(size: 34, weight: .regular, design: .serif))
                .foregroundStyle(theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 700)

            HStack(spacing: 7) {
                Text((engine.item.map { metadata.displayArtist($0) } ?? "").uppercased())
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)

                if let item = engine.item, item.kind == .video, item.width > 0 {
                    dot(theme)
                    Text("\(item.width)×\(item.height)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.muted)
                }
                if engine.upscaling {
                    dot(theme)
                    Text("MetalFX")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(theme.accent)
                }
                if engine.interpolating {
                    dot(theme)
                    Text("Smooth")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(theme.accent.opacity(0.8))
                }
                if app.thermalLimited {
                    dot(theme)
                    Text("Thermal guard")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color(hex: "#C0533A"))
                }
            }

            if !engine.note.isEmpty {
                Text(engine.note)
                    .font(.system(size: 10, design: .serif))
                    .italic()
                    .foregroundStyle(theme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
            }
            if let error = engine.errorText {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: "#C0533A"))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func dot(_ theme: Theme) -> some View {
        Circle()
            .fill(theme.muted.opacity(0.35))
            .frame(width: 2.5, height: 2.5)
    }
}

struct VideoSurface: NSViewRepresentable {
    var engine: MediaEngine

    func makeNSView(context: Context) -> MTKView {
        engine.videoView
    }

    func updateNSView(_ nsView: MTKView, context: Context) {}
}

struct VisualizerView: View {
    @ObservedObject var feed: SpectrumFeed
    var style: VisualizerStyle
    var accent: Color
    var ink: Color
    var dark: Bool

    var body: some View {
        Canvas { context, size in
            let bands = feed.bands
            guard bands.count > 2, size.width > 8, size.height > 4 else { return }
            switch style {
            case .ribbon:
                ribbon(context: context, size: size, bands: bands)
            case .bars:
                bars(context: context, size: size, bands: bands)
            case .bloom:
                bloom(context: context, size: size, bands: bands)
            case .off:
                break
            }
        }
        .opacity(feed.live ? 1 : 0.34)
        .animation(.easeOut(duration: 0.4), value: feed.live)
    }

    private func ribbon(context: GraphicsContext, size: CGSize, bands: [Float]) {
        let count = bands.count
        let baseline = size.height * 0.66
        var path = Path()
        path.move(to: CGPoint(x: 0, y: baseline))
        for index in 0..<count {
            let x = CGFloat(index) / CGFloat(count - 1) * size.width
            let amplitude = CGFloat(max(0.012, bands[index])) * size.height * 0.58
            path.addLine(to: CGPoint(x: x, y: baseline - amplitude))
        }
        for index in stride(from: count - 1, through: 0, by: -1) {
            let x = CGFloat(index) / CGFloat(count - 1) * size.width
            let amplitude = CGFloat(max(0.008, bands[index])) * size.height * 0.30
            path.addLine(to: CGPoint(x: x, y: baseline + amplitude))
        }
        path.closeSubpath()

        let shading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [accent.opacity(0.95), accent.opacity(0.42), accent.opacity(0.02)]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: size.height)
        )
        context.fill(path, with: shading)

        var peakLine = Path()
        var started = false
        for index in 0..<count {
            let value = CGFloat(feed.peaks[index]) * size.height * 0.58
            let point = CGPoint(x: CGFloat(index) / CGFloat(count - 1) * size.width, y: baseline - value)
            if started {
                peakLine.addLine(to: point)
            } else {
                peakLine.move(to: point)
                started = true
            }
        }
        context.stroke(peakLine, with: .color(accent.opacity(0.30)), lineWidth: 1)
    }

    private func bars(context: GraphicsContext, size: CGSize, bands: [Float]) {
        let count = bands.count
        let gap: CGFloat = 1.6
        let width = max(1, (size.width - gap * CGFloat(count - 1)) / CGFloat(count))
        for index in 0..<count {
            let amplitude = CGFloat(max(0.02, bands[index])) * size.height
            let x = CGFloat(index) * (width + gap)
            let rect = CGRect(x: x, y: size.height - amplitude, width: width, height: amplitude)
            let rounded = Path(roundedRect: rect, cornerRadius: min(width / 2, 2.2))
            let opacity = 0.32 + 0.6 * Double(bands[index])
            context.fill(rounded, with: .color(accent.opacity(opacity)))
        }
    }

    private func bloom(context: GraphicsContext, size: CGSize, bands: [Float]) {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.6)
        let energy = CGFloat(feed.level)
        let radius = max(10, size.height * 0.5)
        for ring in 0..<3 {
            let scale = 1.0 - CGFloat(ring) * 0.24
            let opacity = (0.34 - Double(ring) * 0.09) * (0.5 + Double(energy))
            let rect = CGRect(x: center.x - radius * scale,
                              y: center.y - radius * scale * 0.5,
                              width: radius * 2 * scale,
                              height: radius * scale)
            context.fill(Path(ellipseIn: rect), with: .color(accent.opacity(opacity)))
        }
        for index in stride(from: 0, to: bands.count, by: 2) {
            let value = CGFloat(bands[index])
            let x = size.width * (0.06 + 0.88 * CGFloat(index) / CGFloat(bands.count))
            let height = size.height * (0.06 + value * 0.42)
            let rect = CGRect(x: x, y: size.height * 0.7 - height, width: 1.6, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: 0.8), with: .color(accent.opacity(0.4)))
        }
    }
}

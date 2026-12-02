import AppKit
import SwiftUI

/// Small observable holders used instead of @State: this toolchain ships
/// without SwiftUI's macro plugin, so local view state lives in objects.
final class HoverFlag: ObservableObject {
    @Published var hovering = false
}

final class ScrubState: ObservableObject {
    @Published var dragging = false
    @Published var preview: Double = 0
}

// MARK: - Typography

struct SectionLabel: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(1.4)
            .foregroundStyle(color.opacity(0.6))
    }
}

struct Hairline: View {
    var color: Color
    var body: some View {
        Rectangle().fill(color).frame(height: 1)
    }
}

// MARK: - Controls

struct IconButton: View {
    var symbol: String
    var size: CGFloat = 12
    var active: Bool = false
    var accent: Color
    var ink: Color
    var help: String = ""
    var action: () -> Void

    @StateObject private var hoverState = HoverFlag()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? accent : ink.opacity(hoverState.hovering ? 0.95 : 0.62))
                .frame(width: 30, height: 30)
                .background(Circle().fill(ink.opacity(hoverState.hovering ? 0.07 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hoverState.hovering = $0 }
        .help(help)
    }
}

struct Chip: View {
    var title: String
    var selected: Bool
    var accent: Color
    var ink: Color
    var action: () -> Void

    @StateObject private var hoverState = HoverFlag()

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? accent : ink.opacity(hoverState.hovering ? 0.9 : 0.6))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(selected ? accent.opacity(0.13) : ink.opacity(hoverState.hovering ? 0.06 : 0.035))
                )
                .overlay(
                    Capsule().strokeBorder(selected ? accent.opacity(0.35) : ink.opacity(0.07), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onHover { hoverState.hovering = $0 }
    }
}

struct InkToggle: View {
    @Binding var isOn: Bool
    var accent: Color
    var ink: Color

    var body: some View {
        Capsule()
            .fill(isOn ? accent : ink.opacity(0.14))
            .frame(width: 36, height: 21)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 17, height: 17)
                    .padding(2)
                    .shadow(color: Color.black.opacity(0.16), radius: 1.5, y: 1)
            }
            .contentShape(Capsule())
            .onTapGesture {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    isOn.toggle()
                }
            }
    }
}

struct InkSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var accent: Color
    var ink: Color
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let fraction = CGFloat(min(max((value - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.0001), 0), 1))

            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.11)).frame(height: height)
                Capsule().fill(accent).frame(width: max(0, width * fraction), height: height)
                Circle()
                    .fill(accent)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.75), lineWidth: 1))
                    .shadow(color: accent.opacity(0.35), radius: 3)
                    .offset(x: min(max(width * fraction - 6, 0), width - 12))
            }
            .frame(height: 22)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let raw = min(max(Double(drag.location.x / width), 0), 1)
                        value = range.lowerBound + raw * (range.upperBound - range.lowerBound)
                    }
            )
        }
        .frame(height: 22)
    }
}

struct TimeScrubber: View {
    var value: Double
    var duration: Double
    var accent: Color
    var ink: Color
    var onScrub: (Double) -> Void

    @StateObject private var scrub = ScrubState()

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let progress = duration > 0 ? (scrub.dragging ? scrub.preview : value) / duration : 0
            let fraction = CGFloat(min(max(progress, 0), 1))

            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.12)).frame(height: 3)
                Capsule().fill(accent).frame(width: max(0, width * fraction), height: 3)
                Circle()
                    .fill(accent)
                    .frame(width: scrub.dragging ? 13 : 9, height: scrub.dragging ? 13 : 9)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.8), lineWidth: 1))
                    .shadow(color: accent.opacity(0.4), radius: scrub.dragging ? 6 : 3)
                    .offset(x: min(max(width * fraction - (scrub.dragging ? 6.5 : 4.5), 0), width - 13))
                    .animation(.easeOut(duration: 0.12), value: scrub.dragging)
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !scrub.dragging {
                            scrub.dragging = true
                            scrub.preview = value
                        }
                        let raw = min(max(Double(drag.location.x / width), 0), 1)
                        scrub.preview = raw * duration
                    }
                    .onEnded { _ in
                        scrub.dragging = false
                        onScrub(scrub.preview)
                    }
            )
        }
        .frame(height: 24)
    }
}

// MARK: - Artwork

struct ArtworkView: View {
    var item: MediaItem?
    var corner: CGFloat = 14
    var showsInitial = true
    var override: NSImage? = nil

    private var palette: MediaPalette {
        item?.palette ?? MediaPalette.clay
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            LinearGradient(
                colors: [Color(hex: palette.glow), Color(hex: palette.primary), Color(hex: palette.deep)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let image = override ?? ArtworkCache.shared.image(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if showsInitial, let item {
                Text(String(item.title.prefix(1)).uppercased())
                    .font(.system(size: corner * 2.4, weight: .regular, design: .serif))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
        }
        .clipShape(shape)
    }
}

struct MediaGlyph: View {
    var item: MediaItem
    var color: Color
    var body: some View {
        Image(systemName: item.kind.symbol)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(color.opacity(0.65))
    }
}

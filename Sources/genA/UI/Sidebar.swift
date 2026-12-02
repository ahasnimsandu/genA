import AppKit
import SwiftUI

final class SidebarHover: ObservableObject {
    @Published var id: UUID?
}

struct SidebarView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var metadata: MetadataStore
    @StateObject private var hoverState = SidebarHover()

    private var items: [MediaItem] {
        library.filtered(app.filter, search: app.search)
    }

    var body: some View {
        let theme = app.theme
        VStack(alignment: .leading, spacing: 0) {
            header(theme)
            homeRow(theme)
            searchField(theme)
            filterRow(theme)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
            list(theme)
            footer(theme)
        }
        .frame(width: 274)
        .background(theme.canvas.opacity(0.5))
        .overlay(alignment: .trailing) {
            Rectangle().fill(theme.hairline).frame(width: 1)
        }
    }

    private func header(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Wordmark(size: 42, ink: theme.ink, accent: theme.accent)
                Spacer()
                IconButton(symbol: "slider.horizontal.3",
                           size: 11,
                           active: app.studioOpen,
                           accent: theme.accent,
                           ink: theme.ink,
                           help: "Studio") {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) {
                        app.studioOpen.toggle()
                    }
                }
            }
            Text("Media, quietly.")
                .font(.system(size: 11, design: .serif))
                .italic()
                .foregroundStyle(theme.muted)
                .padding(.top, 1)
        }
        .padding(.top, 36)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }

    private func homeRow(_ theme: Theme) -> some View {
        Button {
            app.goHome()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "house")
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 14)
                Text("Home")
                    .font(.system(size: 11.5, weight: app.home ? .semibold : .medium))
                Spacer()
                if !library.items.isEmpty {
                    Text("\(library.items.count)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.muted.opacity(0.7))
                }
            }
            .foregroundStyle(app.home ? theme.ink : theme.muted)
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(app.home ? theme.accent.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func searchField(_ theme: Theme) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(theme.muted)
            TextField("Search library", text: $app.search)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.ink)
            if !app.search.isEmpty {
                Button {
                    app.search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.ink.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private func filterRow(_ theme: Theme) -> some View {
        HStack(spacing: 5) {
            ForEach(LibraryFilter.allCases) { filter in
                Chip(title: filter.label,
                     selected: app.filter == filter,
                     accent: theme.accent,
                     ink: theme.ink) {
                    withAnimation(.easeOut(duration: 0.18)) {
                        app.filter = filter
                    }
                }
            }
            Spacer()
            if let status = library.importStatus {
                Text(status)
                    .font(.system(size: 9))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
            } else {
                Text("\(items.count)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.muted.opacity(0.8))
            }
        }
    }

    private func list(_ theme: Theme) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 2) {
                if items.isEmpty {
                    emptyState(theme)
                }
                ForEach(items) { item in
                    LibraryRow(item: item,
                               theme: theme,
                               playing: app.engine.item?.id == item.id,
                               active: app.engine.item?.id == item.id,
                               hovered: hoverState.id == item.id,
                               title: metadata.displayTitle(item),
                               artist: metadata.displayArtist(item),
                               poster: metadata.poster(for: item))
                        .onHover { hovering in
                            hoverState.id = hovering ? item.id : nil
                        }
                        .onTapGesture {
                            app.play(item)
                        }
                        .contextMenu {
                            Button("Play") { app.play(item) }
                            Button("Reveal in Finder") { app.reveal(item) }
                            Divider()
                            Button("Remove from Library") { app.remove(item) }
                        }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .frame(maxHeight: .infinity)
    }

    private func emptyState(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(app.search.isEmpty ? "Nothing here yet." : "No matches.")
                .font(.system(size: 13, design: .serif))
                .foregroundStyle(theme.ink.opacity(0.8))
            Text(app.search.isEmpty
                 ? "Drop a film or an album anywhere in this window, or add a folder."
                 : "Try a different title, artist or album.")
                .font(.system(size: 10.5))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8)
        .padding(.top, 18)
    }

    private func footer(_ theme: Theme) -> some View {
        VStack(spacing: 10) {
            Hairline(color: theme.hairline)
            Button(action: app.openFiles) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("Add media")
                        .font(.system(size: 11, weight: .medium))
                    Spacer()
                    Text("⌘O")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.muted)
                }
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 10)
                .frame(height: 31)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.ink.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)

            HStack {
                Text("\(library.items.count) item\(library.items.count == 1 ? "" : "s")")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.muted)
                Spacer()
                Text(totalTime)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.muted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private var totalTime: String {
        let seconds = library.totalDuration
        guard seconds > 0 else { return "" }
        let hours = Int(seconds / 3600)
        let minutes = Int((seconds - Double(hours) * 3600) / 60)
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}

struct LibraryRow: View {
    var item: MediaItem
    var theme: Theme
    var playing: Bool
    var active: Bool
    var hovered: Bool
    var title: String? = nil
    var artist: String? = nil
    var poster: NSImage? = nil

    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                ArtworkView(item: item, corner: 7, override: poster)
                    .frame(width: 36, height: 36)
                if playing {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 10, height: 10)
                        .overlay(
                            Image(systemName: "waveform")
                                .font(.system(size: 5.5, weight: .bold))
                                .foregroundStyle(Color.white)
                        )
                        .offset(x: 2, y: 2)
                        .shadow(color: theme.accent.opacity(0.5), radius: 3)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? item.title)
                    .font(.system(size: 12, weight: playing ? .semibold : .regular))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    MediaGlyph(item: item, color: theme.muted)
                    Text(artist ?? item.artist)
                        .font(.system(size: 10))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if playing {
                MiniBars(color: theme.accent)
                    .frame(width: 12, height: 11)
            } else {
                Text(item.durationText)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.muted.opacity(0.75))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(hovered ? theme.ink.opacity(0.05)
                      : (active ? theme.accent.opacity(0.09) : Color.clear))
        )
        .contentShape(Rectangle())
    }
}

struct MiniBars: View {
    var color: Color
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: (width - 3) / 3, height: geometry.size.height * (index == 1 ? 1.0 : (index == 0 ? 0.55 : 0.75)))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

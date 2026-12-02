import AppKit
import SwiftUI

final class BrowseHover: ObservableObject {
    @Published var id: UUID?
}

struct BrowseView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var metadata: MetadataStore

    @StateObject private var hoverState = BrowseHover()

    var body: some View {
        let theme = app.theme
        if library.items.isEmpty {
            emptyState(theme)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 36) {
                    hero(theme)
                    rows(theme)
                }
                .padding(.top, 16)
                .padding(.bottom, 44)
            }
        }
    }

    // MARK: Hero

    private func hero(_ theme: Theme) -> some View {
        let item = app.recentItems.first ?? library.items.first
        let meta = metadata.metadata(for: item)

        return ZStack(alignment: .bottomLeading) {
            if let item, let image = metadata.wide(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 28)
                    .scaleEffect(1.16)
                    .opacity(theme.dark ? 0.62 : 0.72)
            } else {
                LinearGradient(colors: [theme.panel, theme.panelDeep],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }

            LinearGradient(
                stops: [
                    .init(color: theme.canvas.opacity(0.97), location: 0.0),
                    .init(color: theme.canvas.opacity(0.66), location: 0.44),
                    .init(color: theme.canvas.opacity(0.06), location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            LinearGradient(colors: [.clear, theme.canvas.opacity(0.92)],
                           startPoint: .center, endPoint: .bottom)

            HStack(alignment: .bottom, spacing: 22) {
                poster(item: item, meta: meta, width: 148, height: 220, corner: 10)
                    .shadow(color: Color.black.opacity(0.22), radius: 18, y: 10)

                VStack(alignment: .leading, spacing: 11) {
                    if let meta, meta.isPopulated {
                        Text((meta.provider == "TVmaze" ? "SERIES" : "FEATURED").uppercased())
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(1.8)
                            .foregroundStyle(theme.accent)
                    }

                    Text(item.map { metadata.displayTitle($0) } ?? "genA")
                        .font(.system(size: 44, weight: .regular, design: .serif))
                        .foregroundStyle(theme.ink)
                        .lineLimit(2)
                        .shadow(color: theme.canvas.opacity(0.45), radius: 8)

                    if let chips = heroChips(meta), !chips.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(chips, id: \.self) { chip in
                                Text(chip)
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(theme.ink.opacity(0.72))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(theme.surface.opacity(0.72)))
                                    .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 1))
                            }
                        }
                    }

                    Text(meta?.overview?.isEmpty == false
                         ? meta!.overview!
                         : "Drop a film or an episode anywhere in this window and genA will match its poster, story and cast automatically.")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.muted)
                        .lineSpacing(2)
                        .lineLimit(3)
                        .frame(maxWidth: 520, alignment: .leading)

                    HStack(spacing: 10) {
                        if let item {
                            Button {
                                app.play(item)
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                                    Text("Play").font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 18)
                                .frame(height: 36)
                                .background(Capsule().fill(theme.accent))
                                .shadow(color: theme.accent.opacity(0.35), radius: 10, y: 4)
                            }
                            .buttonStyle(.plain)

                            Button {
                                app.openDetail(item)
                            } label: {
                                HStack(spacing: 7) {
                                    Image(systemName: "info.circle").font(.system(size: 11, weight: .medium))
                                    Text("More info").font(.system(size: 12, weight: .medium))
                                }
                                .foregroundStyle(theme.ink)
                                .padding(.horizontal, 16)
                                .frame(height: 36)
                                .background(Capsule().fill(theme.surface.opacity(0.78)))
                                .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }

                        if meta == nil {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Matching details…")
                                    .font(.system(size: 10))
                                    .foregroundStyle(theme.muted)
                            }
                            .padding(.leading, 4)
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: 560, alignment: .leading)
            }
            .padding(.horizontal, 30)
            .padding(.bottom, 28)
        }
        .frame(height: 430)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.ink.opacity(0.06), lineWidth: 1)
        )
        .padding(.horizontal, 26)
    }

    private func heroChips(_ meta: MediaMetadata?) -> [String]? {
        guard let meta else { return nil }
        var chips: [String] = []
        if let year = meta.yearText { chips.append(year) }
        if let rating = meta.ratingText { chips.append("★ \(rating)") }
        if let content = meta.contentRating { chips.append(content) }
        if let genres = meta.genreText { chips.append(genres) }
        if let runtime = meta.runtimeText { chips.append(runtime) }
        if let episode = meta.episodeText { chips.append(episode) }
        return chips
    }

    private func poster(item: MediaItem?, meta: MediaMetadata?, width: CGFloat, height: CGFloat,
                       corner: CGFloat) -> some View {
        ArtworkView(item: item,
                    corner: corner,
                    override: metadata.poster(for: item))
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
    }

    // MARK: Rows

    private func rows(_ theme: Theme) -> some View {
        let films = library.items.filter { $0.kind == .video && !metadata.isSeries($0) }
        let series = library.items.filter { metadata.isSeries($0) }
        let recents = app.recentItems

        return VStack(alignment: .leading, spacing: 34) {
            if !recents.isEmpty {
                row("Continue Watching", items: recents, theme: theme)
            }
            if !series.isEmpty {
                row("Series", items: series, theme: theme)
            }
            if !films.isEmpty {
                row("Films", items: films, theme: theme)
            }
            if !library.items.isEmpty {
                row("Recently Added", items: Array(library.items.prefix(18)), theme: theme)
            }
            if library.items.count > 18 {
                row("Your Library", items: library.items, theme: theme)
            }
        }
        .padding(.horizontal, 26)
    }

    private func row(_ title: String, items: [MediaItem], theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 19, weight: .regular, design: .serif))
                    .foregroundStyle(theme.ink)
                Text("\(items.count)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(theme.muted.opacity(0.7))
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(items) { item in
                        BrowseCard(item: item,
                                   title: metadata.displayTitle(item),
                                   subtitle: metadata.subtitle(for: item),
                                   poster: metadata.poster(for: item),
                                   rating: metadata.metadata(for: item)?.ratingText,
                                   contentRating: metadata.metadata(for: item)?.contentRating,
                                   theme: theme,
                                   hovered: hoverState.id == item.id) {
                            app.openDetail(item)
                        } onHover: { hovering in
                            hoverState.id = hovering ? item.id : nil
                        }
                        .contextMenu {
                            Button("Play") { app.play(item) }
                            Button("More Info") { app.openDetail(item) }
                            Divider()
                            Button("Refresh Metadata") { app.refreshMetadata(for: item) }
                            Button("Reveal in Finder") { app.reveal(item) }
                            Divider()
                            Button("Remove from Library") { app.remove(item) }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .padding(.horizontal, -2)
        }
    }

    // MARK: Empty

    private func emptyState(_ theme: Theme) -> some View {
        VStack(spacing: 0) {
            Spacer()
            Wordmark(size: 92, ink: theme.ink, accent: theme.accent)
            Text("Your library, curated.")
                .font(.system(size: 20, design: .serif))
                .italic()
                .foregroundStyle(theme.muted)
                .padding(.top, 8)
            Text("Add a film or an episode and genA fetches the poster, story,\ncast and rating by itself.")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.muted.opacity(0.85))
                .lineSpacing(3)
                .padding(.top, 14)

            Button(action: app.openFiles) {
                HStack(spacing: 7) {
                    Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                    Text("Add media").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 18)
                .frame(height: 36)
                .glassEffect(.regular.tint(theme.accent.opacity(0.12)).interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, 24)

            HStack(spacing: 22) {
                hint(theme, icon: "arrow.down.doc", text: "Drop a file")
                hint(theme, icon: "sparkles", text: "Automatic matching")
                hint(theme, icon: "film.stack", text: "Films & series")
            }
            .padding(.top, 28)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hint(_ theme: Theme, icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(theme.muted.opacity(0.7))
            Text(text)
                .font(.system(size: 9.5))
                .foregroundStyle(theme.muted.opacity(0.8))
        }
    }
}

struct BrowseCard: View {
    var item: MediaItem
    var title: String
    var subtitle: String
    var poster: NSImage?
    var rating: String?
    var contentRating: String?
    var theme: Theme
    var hovered: Bool
    var action: () -> Void
    var onHover: (Bool) -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topLeading) {
                    ArtworkView(item: item, corner: 8, override: poster)
                        .frame(width: 152, height: 225)

                    HStack {
                        if let contentRating {
                            Text(contentRating)
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(theme.ink.opacity(0.8))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(theme.surface.opacity(0.85)))
                        }
                        Spacer()
                        if let rating {
                            HStack(spacing: 2) {
                                Image(systemName: "star.fill").font(.system(size: 6))
                                Text(rating).font(.system(size: 8, weight: .semibold))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.black.opacity(0.45)))
                        }
                    }
                    .padding(7)

                    if hovered {
                        ZStack {
                            Color.black.opacity(0.26)
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.white)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(theme.accent))
                                .shadow(color: theme.accent.opacity(0.45), radius: 8)
                        }
                        .transition(.opacity)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(hovered ? theme.accent.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(hovered ? 0.26 : 0.12),
                        radius: hovered ? 16 : 6,
                        y: hovered ? 10 : 3)
                .scaleEffect(hovered ? 1.035 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.86), value: hovered)

                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
            }
            .frame(width: 152, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .help(title)
    }
}

struct DetailSheet: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var metadata: MetadataStore

    var item: MediaItem

    var body: some View {
        let theme = app.theme
        let meta = metadata.metadata(for: item)

        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                ArtworkView(item: item, corner: 0, override: metadata.poster(for: item))
                    .frame(width: 310)
                LinearGradient(colors: [.clear, Color.black.opacity(0.55)],
                               startPoint: .center, endPoint: .bottom)
                HStack(spacing: 5) {
                    Image(systemName: item.kind.symbol).font(.system(size: 8, weight: .semibold))
                    Text(item.kind.label.uppercased()).font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.black.opacity(0.4)))
                .padding(12)
            }
            .frame(width: 310)
            .clipped()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(metadata.displayTitle(item))
                        .font(.system(size: 36, weight: .regular, design: .serif))
                        .foregroundStyle(theme.ink)
                        .lineLimit(3)

                    if let summary = meta?.summaryLine, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(theme.muted)
                            .tracking(0.2)
                    }

                    if let episodeTitle = meta?.episodeTitle, !episodeTitle.isEmpty {
                        Text(episodeTitle)
                            .font(.system(size: 14, design: .serif))
                            .foregroundStyle(theme.ink.opacity(0.85))
                    }

                    Text(meta?.overview?.isEmpty == false
                         ? meta!.overview!
                         : "No description yet. genA matches details automatically when the title can be identified.")
                        .font(.system(size: 11.5))
                        .lineSpacing(4)
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    if let episodeOverview = meta?.episodeOverview, !episodeOverview.isEmpty,
                       episodeOverview != meta?.overview {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: "This episode", color: theme.ink)
                            Text(episodeOverview)
                                .font(.system(size: 11))
                                .lineSpacing(3)
                                .foregroundStyle(theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let cast = meta?.cast, !cast.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: "Cast", color: theme.ink)
                            FlowChips(items: Array(cast.prefix(6)), theme: theme)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            app.play(item)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                                Text("Play").font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 20)
                            .frame(height: 36)
                            .background(Capsule().fill(theme.accent))
                        }
                        .buttonStyle(.plain)

                        Button {
                            app.reveal(item)
                        } label: {
                            Text("Reveal in Finder")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.ink)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(Capsule().fill(theme.ink.opacity(0.06)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            app.refreshMetadata(for: item)
                        } label: {
                            Text("Refresh details")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.ink)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(Capsule().fill(theme.ink.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)

                    HStack(spacing: 5) {
                        Image(systemName: "sparkle.magnifyingglass").font(.system(size: 8.5))
                        Text(providerLine(meta))
                            .font(.system(size: 8.5, design: .monospaced))
                    }
                    .foregroundStyle(theme.muted.opacity(0.6))

                    if metadata.loading.contains(item.path) {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Matching online details…")
                                .font(.system(size: 9.5))
                                .foregroundStyle(theme.muted)
                        }
                    }
                }
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
            .background(theme.surface)
        }
        .frame(width: 840, height: 552)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(theme.dark ? 0.6 : 0.22), radius: 44, y: 22)
        .overlay(alignment: .topTrailing) {
            Button {
                app.closeDetail()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(theme.ink.opacity(0.65))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(theme.ink.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .padding(12)
        }
    }

    private func providerLine(_ meta: MediaMetadata?) -> String {
        guard let meta, !meta.provider.isEmpty else { return "LOCAL FILE · NO MATCH YET" }
        return "\(meta.provider.uppercased()) · \(item.path.isEmpty ? "" : (item.path as NSString).lastPathComponent)"
    }
}

struct FlowChips: View {
    var items: [String]
    var theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.system(size: 10))
                    .foregroundStyle(theme.ink.opacity(0.72))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(theme.ink.opacity(0.05)))
            }
        }
    }
}

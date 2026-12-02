import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var metadata: MetadataStore

    var body: some View {
        let theme = app.theme
        ZStack {
            BackdropView(theme: theme,
                         palette: app.palette,
                         style: app.settings.backdrop,
                         animate: app.settings.animateBackdrop,
                         cover: ArtworkCache.shared.image(for: app.engine.item))

            HStack(spacing: 0) {
                SidebarView()
                MainColumn()
                if app.studioOpen {
                    StudioPanel(engine: app.engine)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            if let detail = app.detail {
                ZStack {
                    Color.black.opacity(theme.dark ? 0.46 : 0.28)
                        .ignoresSafeArea()
                        .onTapGesture { app.closeDetail() }
                    DetailSheet(item: detail)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
                .zIndex(20)
            }

            if let toast = app.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular.tint(theme.accent.opacity(0.10)), in: .capsule)
                        .padding(.bottom, 26)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if app.dropActive {
                dropOverlay(theme)
            }
        }
        .frame(minWidth: 1080, minHeight: 700)
        .preferredColorScheme(app.settings.appearance == .nocturne
                              ? .dark
                              : (app.settings.appearance == .daylight ? .light : nil))
        .background(WindowStyling(theme: theme))
        .onDrop(of: [.fileURL], isTargeted: $app.dropActive) { providers in
            app.acceptDrop(providers)
        }
    }

    private func dropOverlay(_ theme: Theme) -> some View {
        ZStack {
            theme.canvas.opacity(0.35)
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
                .foregroundStyle(theme.accent.opacity(0.65))
                .padding(28)
            VStack(spacing: 10) {
                Wordmark(size: 44, ink: theme.ink, accent: theme.accent)
                Text("Release to add to your library")
                    .font(.system(size: 12, design: .serif))
                    .italic()
                    .foregroundStyle(theme.muted)
            }
        }
        .transition(.opacity)
        .allowsHitTesting(false)
    }
}

struct MainColumn: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            if app.home || !app.engine.hasItem {
                BrowseView()
            } else {
                NowPlayingView(engine: app.engine)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TopBar: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        let theme = app.theme
        HStack(spacing: 7) {
            if !app.home {
                Button {
                    app.goHome()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 8.5, weight: .semibold))
                        Text("Home")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(theme.muted)
                    .padding(.horizontal, 8)
                    .frame(height: 23)
                    .background(Capsule().fill(theme.ink.opacity(0.05)))
                }
                .buttonStyle(.plain)
            }
            Text(app.home ? "Browse" : app.collectionTitle)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.muted)
            Text("/")
                .font(.system(size: 10))
                .foregroundStyle(theme.muted.opacity(0.45))
            Text(app.home ? "Library" : (app.engine.item?.title ?? "Nothing playing"))
                .font(.system(size: 12, design: .serif))
                .foregroundStyle(theme.ink.opacity(0.85))
                .lineLimit(1)

            Spacer()

            IconButton(symbol: "arrow.up.left.and.arrow.down.right",
                       size: 10.5,
                       accent: theme.accent,
                       ink: theme.ink,
                       help: "Full screen (⌃⌘F)") {
                app.toggleFullScreen()
            }
            IconButton(symbol: "folder", size: 11, accent: theme.accent, ink: theme.ink, help: "Open media") {
                app.openFiles()
            }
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
        .padding(.horizontal, 26)
        .frame(height: 54)
        .background(alignment: .bottom) {
            Rectangle().fill(theme.hairline).frame(height: 1)
        }
    }
}

struct IdleStage: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            Spacer()
            Wordmark(size: 96, ink: theme.ink, accent: theme.accent)
            Text("A player for people who notice.")
                .font(.system(size: 19, design: .serif))
                .italic()
                .foregroundStyle(theme.muted)
                .padding(.top, 6)
            Text("Made by Ahas · Live for IU")
                .font(.system(size: 9.5, weight: .medium))
                .tracking(1.1)
                .foregroundStyle(theme.accent.opacity(0.8))
                .padding(.top, 8)
            Text("Liquid glass, MetalFX upscaling, optical-flow motion, and a listening\nstage tuned for headphones.")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.muted.opacity(0.85))
                .lineSpacing(3)
                .padding(.top, 14)

            Button(action: app.openFiles) {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Add media")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 18)
                .frame(height: 36)
                .glassEffect(.regular.tint(theme.accent.opacity(0.12)).interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, 26)

            HStack(spacing: 22) {
                hint(theme, icon: "arrow.down.doc", text: "Drop a file")
                hint(theme, icon: "folder", text: "⌘O to open")
                hint(theme, icon: "sparkles", text: "MetalFX ready")
            }
            .padding(.top, 30)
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

struct WindowStyling: NSViewRepresentable {
    var theme: Theme

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { configure(nsView.window) }
    }

    private func configure(_ window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 1080, height: 700)
        window.backgroundColor = NSColor(theme.canvas)
        window.appearance = theme.dark ? NSAppearance(named: .darkAqua) : NSAppearance(named: .aqua)
    }
}

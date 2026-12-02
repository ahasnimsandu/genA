import SwiftUI

struct TransportView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var engine: MediaEngine

    var body: some View {
        let theme = app.theme
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                ClockText(text: MediaItem.clock(engine.position), size: 32, color: theme.ink.opacity(0.78))
                    .frame(width: 66, alignment: .leading)
                TimeScrubber(value: engine.position,
                             duration: max(engine.duration, 0.01),
                             accent: theme.accent,
                             ink: theme.ink) { value in
                    engine.seek(to: value)
                }
                ClockText(text: MediaItem.clock(engine.duration), size: 32, color: theme.muted)
                    .frame(width: 66, alignment: .trailing)
            }
            .frame(maxWidth: 760)

            HStack(spacing: 0) {
                HStack(spacing: 2) {
                    IconButton(symbol: "shuffle",
                               size: 11,
                               active: app.settings.shuffle,
                               accent: theme.accent,
                               ink: theme.ink,
                               help: "Shuffle") {
                        app.settings.shuffle.toggle()
                    }
                    IconButton(symbol: app.settings.loop.symbol,
                               size: 11,
                               active: app.settings.loop != .off,
                               accent: theme.accent,
                               ink: theme.ink,
                               help: "Loop") {
                        app.settings.loop = app.settings.loop == .off ? .all : (app.settings.loop == .all ? .one : .off)
                    }
                }
                .frame(width: 96, alignment: .leading)

                Spacer(minLength: 8)

                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 8) {
                        IconButton(symbol: "backward.fill", size: 13, accent: theme.accent, ink: theme.ink, help: "Previous") {
                            engine.previous()
                        }
                        .frame(width: 34, height: 34)

                        Button(action: engine.togglePlay) {
                            ZStack {
                                Circle()
                                    .fill(theme.accent)
                                    .frame(width: 46, height: 46)
                                    .shadow(color: theme.accent.opacity(0.35), radius: 10, y: 4)
                                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color.white)
                                    .offset(x: engine.isPlaying ? 0 : 1.5)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(engine.isPlaying ? "Pause" : "Play")

                        IconButton(symbol: "forward.fill", size: 13, accent: theme.accent, ink: theme.ink, help: "Next") {
                            engine.next()
                        }
                        .frame(width: 34, height: 34)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .glassEffect(.regular.tint(theme.accent.opacity(0.08 + 0.10 * app.settings.glass)).interactive(),
                                 in: .capsule)
                }

                Spacer(minLength: 8)

                HStack(spacing: 7) {
                    IconButton(symbol: engine.volume < 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                               size: 10.5,
                               accent: theme.accent,
                               ink: theme.ink,
                               help: "Volume") {
                        engine.volume = engine.volume < 0.01 ? 0.75 : 0
                    }
                    InkSlider(value: $engine.volume, range: 0...1, accent: theme.accent, ink: theme.ink)
                        .frame(width: 84)
                }
                .frame(width: 140, alignment: .trailing)
            }
            .frame(maxWidth: 800)
        }
        .padding(.horizontal, 10)
    }
}

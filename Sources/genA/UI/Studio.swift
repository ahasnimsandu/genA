import SwiftUI

struct StudioPanel: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var engine: MediaEngine

    var body: some View {
        let theme = app.theme
        VStack(spacing: 0) {
            header(theme)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    pictureCard(theme)
                    soundCard(theme)
                    appearanceCard(theme)
                    libraryCard(theme)
                    about(theme)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 20)
            }
        }
        .frame(width: 322)
        .background(theme.canvas.opacity(0.72))
        .overlay(alignment: .leading) {
            Rectangle().fill(theme.hairline).frame(width: 1)
        }
    }

    private func header(_ theme: Theme) -> some View {
        HStack {
            SectionLabel(text: "Studio", color: theme.ink)
            Spacer()
            IconButton(symbol: "xmark", size: 9, accent: theme.accent, ink: theme.ink, help: "Close Studio") {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) {
                    app.studioOpen = false
                }
            }
        }
        .padding(.top, 38)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    // MARK: Picture

    private func pictureCard(_ theme: Theme) -> some View {
        StudioCard(title: "Picture", theme: theme) {
            VStack(alignment: .leading, spacing: 12) {
                StudioSegments(options: UpscaleMode.allCases,
                               selection: $app.settings.upscale,
                               label: { $0.label },
                               theme: theme)
                Text(app.settings.upscale.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                statusLine(theme)

                Hairline(color: theme.hairline)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Motion smoothing")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                        Text("Optical-flow retiming, true to the source")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.muted)
                    }
                    Spacer()
                    InkToggle(isOn: $app.settings.interpolate, accent: theme.accent, ink: theme.ink)
                }

                if app.settings.interpolate {
                    HStack(spacing: 10) {
                        Text("Strength")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.muted)
                            .frame(width: 52, alignment: .leading)
                        InkSlider(value: $app.settings.interpolationStrength,
                                  range: 0...1,
                                  accent: theme.accent,
                                  ink: theme.ink)
                        Text("\(Int(app.settings.interpolationStrength * 100))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .frame(width: 24, alignment: .trailing)
                    }
                }

                HStack {
                    Text("Playback speed")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text(String(format: "%.2f×", app.settings.speed))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(theme.muted)
                }
                InkSlider(value: $app.settings.speed, range: 0.5...2, accent: theme.accent, ink: theme.ink)
            }
        }
    }

    private func statusLine(_ theme: Theme) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(engine.upscaling ? theme.accent : theme.muted.opacity(0.45))
                .frame(width: 5, height: 5)
            Text(app.thermalLimited
                 ? "Thermal guard · MetalFX paused until the Mac cools"
                 : (engine.upscaling
                    ? "MetalFX is reconstructing this frame"
                    : (app.settings.upscale == .off ? "Native passthrough" : "MetalFX ready at maximum when needed")))
                .font(.system(size: 9.5))
                .foregroundStyle(theme.muted)
        }
    }

    // MARK: Sound

    private func soundCard(_ theme: Theme) -> some View {
        StudioCard(title: "Sound", theme: theme) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Spatial audio")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                        Text("HRTF stage, headphones tuned")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.muted)
                    }
                    Spacer()
                    InkToggle(isOn: $app.settings.spatialAudio, accent: theme.accent, ink: theme.ink)
                }

                HStack(spacing: 5) {
                    ForEach(SpatialProfile.allCases) { profile in
                        Chip(title: profile.label,
                             selected: app.settings.spatialProfile == profile,
                             accent: theme.accent,
                             ink: theme.ink) {
                            app.settings.spatialProfile = profile
                        }
                    }
                }
                Text(app.settings.spatialProfile.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Text("Width")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.muted)
                        .frame(width: 52, alignment: .leading)
                    InkSlider(value: $app.settings.spatialStrength,
                              range: 0...1.5,
                              accent: theme.accent,
                              ink: theme.ink)
                    Text(String(format: "%.2f×", app.settings.spatialStrength))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(theme.muted)
                        .frame(width: 32, alignment: .trailing)
                }

                HStack {
                    Text("Thermal guard")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.ink)
                    Text("pause MetalFX when the Mac runs warm")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.muted)
                    Spacer()
                    InkToggle(isOn: $app.settings.thermalProtection, accent: theme.accent, ink: theme.ink)
                }

                Hairline(color: theme.hairline)

                HStack {
                    Text("Equalizer")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Text("±12 dB")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.muted)
                }

                EQControl(theme: theme)

                HStack(spacing: 5) {
                    ForEach(EQPreset.allCases) { preset in
                        Chip(title: preset.label,
                             selected: app.settings.eq == preset.gains,
                             accent: theme.accent,
                             ink: theme.ink) {
                            withAnimation(.easeOut(duration: 0.2)) {
                                app.settings.eq = preset.gains
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    Text("Preamp")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.muted)
                        .frame(width: 52, alignment: .leading)
                    InkSlider(value: $app.settings.preamp, range: -12...12, accent: theme.accent, ink: theme.ink)
                    Text(String(format: "%+.0f", app.settings.preamp))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(theme.muted)
                        .frame(width: 24, alignment: .trailing)
                }

                HStack(spacing: 5) {
                    ForEach(VisualizerStyle.allCases) { style in
                        Chip(title: style.label,
                             selected: app.settings.visualizer == style,
                             accent: theme.accent,
                             ink: theme.ink) {
                            app.settings.visualizer = style
                        }
                    }
                }
            }
        }
    }

    // MARK: Appearance

    private func appearanceCard(_ theme: Theme) -> some View {
        StudioCard(title: "Appearance", theme: theme) {
            VStack(alignment: .leading, spacing: 12) {
                StudioSegments(options: AppearanceMode.allCases,
                               selection: $app.settings.appearance,
                               label: { $0.label },
                               theme: theme)

                HStack(spacing: 9) {
                    ForEach(AccentOption.all) { option in
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                app.settings.accent = option.name
                            }
                        } label: {
                            Circle()
                                .fill(option.color)
                                .frame(width: 19, height: 19)
                                .overlay(
                                    Circle()
                                        .strokeBorder(theme.ink.opacity(app.settings.accent == option.name ? 0.45 : 0.10),
                                                      lineWidth: app.settings.accent == option.name ? 1.5 : 1)
                                )
                                .overlay(
                                    Circle()
                                        .strokeBorder(theme.canvas, lineWidth: 2)
                                        .padding(-3)
                                        .opacity(app.settings.accent == option.name ? 1 : 0)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(option.name)
                    }
                    Spacer()
                }

                HStack(spacing: 5) {
                    ForEach(BackdropStyle.allCases) { style in
                        Chip(title: style.label,
                             selected: app.settings.backdrop == style,
                             accent: theme.accent,
                             ink: theme.ink) {
                            app.settings.backdrop = style
                        }
                    }
                }

                HStack {
                    Text("Drift")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.ink)
                    Text("slow ambient motion")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.muted)
                    Spacer()
                    InkToggle(isOn: $app.settings.animateBackdrop, accent: theme.accent, ink: theme.ink)
                }

                sliderRow(theme,
                          title: "Corner radius",
                          value: $app.settings.cornerRadius,
                          range: 8...30,
                          readout: "\(Int(app.settings.cornerRadius))")

                sliderRow(theme,
                          title: "Glass",
                          value: $app.settings.glass,
                          range: 0.2...1,
                          readout: "\(Int(app.settings.glass * 100))%")
            }
        }
    }

    private func sliderRow(_ theme: Theme, title: String, value: Binding<Double>,
                           range: ClosedRange<Double>, readout: String) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text(readout)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.muted)
            }
            InkSlider(value: value, range: range, accent: theme.accent, ink: theme.ink)
        }
    }

    private func libraryCard(_ theme: Theme) -> some View {
        StudioCard(title: "Library", theme: theme) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Online details")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.ink)
                        Text("Posters, cast and story from TVmaze, Wikipedia and Apple Music")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    InkToggle(isOn: $app.settings.onlineMetadata, accent: theme.accent, ink: theme.ink)
                }

                Button {
                    app.refreshAllMetadata()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Refresh all details")
                            .font(.system(size: 10.5, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.ink.opacity(0.05)))
                }
                .buttonStyle(.plain)
                .disabled(!app.settings.onlineMetadata)
                .opacity(app.settings.onlineMetadata ? 1 : 0.45)

                Button {
                    app.verifyLibrary()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Verify library")
                            .font(.system(size: 10.5, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.ink.opacity(0.05)))
                }
                .buttonStyle(.plain)

                if let status = app.library.verificationStatus {
                    Text(status)
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func about(_ theme: Theme) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Wordmark(size: 26, ink: theme.ink.opacity(0.75), accent: theme.accent.opacity(0.85))
                Text("1.1 · MetalFX · \(ProcessInfo.processInfo.operatingSystemVersionString)")
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(theme.muted.opacity(0.7))
                    .lineLimit(2)
                Spacer()
            }
            Text("Made by Ahas")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(theme.ink.opacity(0.8))
            Text("Live for IU")
                .font(.system(size: 10.5, design: .serif))
                .italic()
                .foregroundStyle(theme.accent.opacity(0.9))
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
    }
}

// MARK: - Studio building blocks

struct StudioCard<Content: View>: View {
    var title: String
    var theme: Theme
    var content: Content

    init(title: String, theme: Theme, @ViewBuilder content: () -> Content) {
        self.title = title
        self.theme = theme
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: title, color: theme.ink)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.surface.opacity(theme.dark ? 0.62 : 0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.hairline, lineWidth: 1)
        )
    }
}

struct StudioSegments<T: Hashable & Identifiable>: View {
    var options: [T]
    @Binding var selection: T
    var label: (T) -> String
    var theme: Theme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(.system(size: 10.5, weight: selection == option ? .semibold : .medium))
                        .foregroundStyle(selection == option ? theme.ink : theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background {
                            if selection == option {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(theme.dark ? Color.white.opacity(0.10) : Color.white.opacity(0.9))
                                    .shadow(color: Color.black.opacity(theme.dark ? 0.2 : 0.06), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.ink.opacity(0.055)))
    }
}

struct EQControl: View {
    @EnvironmentObject var app: AppModel
    var theme: Theme

    private let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<10, id: \.self) { index in
                VStack(spacing: 3) {
                    EQBand(value: app.bindEQ(index), accent: theme.accent, ink: theme.ink)
                        .frame(height: 64)
                    Text(labels[index])
                        .font(.system(size: 7, weight: .medium))
                        .foregroundStyle(theme.muted.opacity(0.7))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct EQBand: View {
    @Binding var value: Double
    var accent: Color
    var ink: Color

    var body: some View {
        GeometryReader { geometry in
            let height = max(geometry.size.height, 1)
            let mid = height / 2
            let normalized = CGFloat(min(max(value / 12, -1), 1))
            let knobY = mid - normalized * (mid - 5)

            ZStack {
                Capsule()
                    .fill(ink.opacity(0.07))
                    .frame(width: 3.5)
                Rectangle()
                    .fill(accent.opacity(0.55))
                    .frame(width: 3.5, height: abs(mid - knobY))
                    .position(x: geometry.size.width / 2, y: (mid + knobY) / 2)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(accent)
                    .frame(width: 13, height: 3)
                    .position(x: geometry.size.width / 2, y: knobY)
                    .shadow(color: accent.opacity(0.35), radius: 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let raw = 1 - Double(drag.location.y / height)
                        let gain = (min(max(raw, 0), 1) * 24 - 12)
                        value = (gain * 2).rounded() / 2
                    }
            )
        }
    }
}

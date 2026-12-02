import AppKit
import SwiftUI

@main
struct GenAApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @StateObject private var app = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.library)
                .frame(minWidth: 1080, minHeight: 700)
        }
        .defaultSize(width: 1280, height: 840)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Media…") {
                    AppModel.shared.openFiles()
                }
                .keyboardShortcut("o")
            }
            CommandMenu("Playback") {
                Button("Play / Pause") {
                    AppModel.shared.togglePlay()
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Next") {
                    AppModel.shared.engine.next()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command])

                Button("Previous") {
                    AppModel.shared.engine.previous()
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command])

                Divider()

                Button("Toggle Studio") {
                    AppModel.shared.studioOpen.toggle()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Add Media…") {
                    AppModel.shared.openFiles()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

import AppKit
import SwiftUI
import UserNotifications

@main
struct GenAApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @StateObject private var app = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.library)
                .environmentObject(app.metadata)
                .frame(minWidth: 1080, minHeight: 700)
        }
        .defaultSize(width: 1280, height: 840)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About genA") {
                    AppModel.shared.showAboutPanel()
                }
            }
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

                Button("Seek Back 5 Seconds") {
                    AppModel.shared.engine.skip(by: -5)
                }
                .keyboardShortcut(.leftArrow, modifiers: [.option])

                Button("Seek Forward 5 Seconds") {
                    AppModel.shared.engine.skip(by: 5)
                }
                .keyboardShortcut(.rightArrow, modifiers: [.option])

                Button("Volume Up") {
                    AppModel.shared.engine.volume = min(1, AppModel.shared.engine.volume + 0.05)
                }
                .keyboardShortcut(.upArrow, modifiers: [.option])

                Button("Volume Down") {
                    AppModel.shared.engine.volume = max(0, AppModel.shared.engine.volume - 0.05)
                }
                .keyboardShortcut(.downArrow, modifiers: [.option])

                Button("Mute") {
                    AppModel.shared.engine.volume = AppModel.shared.engine.volume < 0.01 ? 0.75 : 0
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

                Button("Enter Full Screen") {
                    AppModel.shared.toggleFullScreen()
                }
                .keyboardShortcut("f", modifiers: [.control, .command])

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

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        UNUserNotificationCenter.current().delegate = self

        let arguments = CommandLine.arguments.dropFirst()
            .map { URL(fileURLWithPath: $0) }
            .filter { LibraryStore.isMedia($0) }
        if !arguments.isEmpty {
            AppModel.shared.openExternally(arguments)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let media = urls.filter { LibraryStore.isMedia($0) }
        if !media.isEmpty {
            AppModel.shared.openExternally(media)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

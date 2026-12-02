import Foundation
import UserNotifications

/// Watches macOS's public thermal-pressure signal. There is no supported,
/// privileged-free way to read the SMC temperature sensors, so genA uses the
/// same signal the scheduler uses to throttle the machine: nominal/fair is
/// normal, serious/critical is "too hot". When that happens the renderer drops
/// MetalFX and motion smoothing until the system reports nominal again.
final class ThermalGuard: ObservableObject {
    @Published private(set) var state: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var limited = false

    var onChange: ((Bool) -> Void)?

    private var observer: NSObjectProtocol?
    private var lastNotified: Bool?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.evaluate()
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        evaluate()
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func evaluate() {
        let current = ProcessInfo.processInfo.thermalState
        state = current
        let hot = current == .serious || current == .critical
        guard hot != limited else { return }

        limited = hot
        onChange?(hot)
        notify(hot)
    }

    private func notify(_ hot: Bool) {
        guard lastNotified != hot else { return }
        lastNotified = hot

        let content = UNMutableNotificationContent()
        content.title = hot ? "genA paused MetalFX" : "genA restored MetalFX"
        content.body = hot
            ? "Your Mac is running warm. Upscaling and motion smoothing are paused until it cools."
            : "Temperatures are back to normal. MetalFX and motion smoothing are on again."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "genA.thermal.\(hot ? "hot" : "cool")",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

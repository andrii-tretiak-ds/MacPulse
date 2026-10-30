import AppKit

@main
enum MacPulseApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate // weak reference: keep the delegate alive for the app's lifetime
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// Owns the monitor and the status item, and pauses sampling whenever nobody can see the values.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = SystemMonitor()
    private var statusBar: StatusBarController?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBar = StatusBarController(monitor: monitor)

        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, SuspendReason, Bool)] = [
            (NSWorkspace.willSleepNotification, .systemSleep, true),
            (NSWorkspace.didWakeNotification, .systemSleep, false),
            (NSWorkspace.screensDidSleepNotification, .displaySleep, true),
            (NSWorkspace.screensDidWakeNotification, .displaySleep, false),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionInactive, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionInactive, false),
        ]
        for (name, reason, suspended) in events {
            observe(name, on: workspace, reason: reason, suspended: suspended)
        }
        // Lock screen without display sleep; long-standing (undocumented) distributed notifications.
        let distributed = DistributedNotificationCenter.default()
        observe(Notification.Name("com.apple.screenIsLocked"), on: distributed, reason: .screenLocked, suspended: true)
        observe(Notification.Name("com.apple.screenIsUnlocked"), on: distributed, reason: .screenLocked, suspended: false)
        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        for (center, observer) in observers { center.removeObserver(observer) }
        observers.removeAll()
        monitor.stop()
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter, reason: SuspendReason, suspended: Bool) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.monitor.setSuspended(suspended, reason: reason) }
        }
        observers.append((center, observer))
    }
}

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
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBar = StatusBarController(monitor: monitor)

        let center = NSWorkspace.shared.notificationCenter
        let pausing: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ]
        let resuming: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        for (names, suspended) in [(pausing, true), (resuming, false)] {
            for name in names {
                observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.monitor.setSuspended(suspended) }
                })
            }
        }
        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        monitor.stop()
    }
}

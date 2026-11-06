import Foundation
import ServiceManagement

/// User settings. Written to UserDefaults only when a value changes.
@MainActor
final class Preferences: ObservableObject {
    private enum Key {
        static let showCPU = "showCPU"
        static let showMemory = "showMemory"
        static let showCPUTemperature = "showCPUTemperature"
        static let showGPUTemperature = "showGPUTemperature"
        static let showSoCTemperature = "showSoCTemperature"
        static let menuBarRefreshSeconds = "menuBarRefreshSeconds"
    }

    @Published var showCPU: Bool { didSet { store(showCPU, Key.showCPU) } }
    @Published var showMemory: Bool { didSet { store(showMemory, Key.showMemory) } }
    @Published var showCPUTemperature: Bool { didSet { store(showCPUTemperature, Key.showCPUTemperature) } }
    @Published var showGPUTemperature: Bool { didSet { store(showGPUTemperature, Key.showGPUTemperature) } }
    @Published var showSoCTemperature: Bool { didSet { store(showSoCTemperature, Key.showSoCTemperature) } }
    /// Menu bar refresh intervals offered in Settings.
    static let refreshOptions = [1, 2, 5, 10]

    /// How often the menu bar CPU/RAM values refresh, one of `refreshOptions`. The dashboard always
    /// uses 2 s.
    @Published var menuBarRefreshSeconds: Int {
        didSet {
            defaults.set(menuBarRefreshSeconds, forKey: Key.menuBarRefreshSeconds)
            onChange?()
        }
    }

    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginItemMessage: String?

    /// Called after any menu bar setting change.
    var onChange: (() -> Void)?

    private let defaults = UserDefaults.standard

    init() {
        // CPU and RAM always fit next to the notch; temperatures live in the dashboard by default.
        defaults.register(defaults: [
            Key.showCPU: true, Key.showMemory: true, Key.showCPUTemperature: false,
            Key.showGPUTemperature: false, Key.showSoCTemperature: false,
            Key.menuBarRefreshSeconds: 2,
        ])
        showCPU = defaults.bool(forKey: Key.showCPU)
        showMemory = defaults.bool(forKey: Key.showMemory)
        showCPUTemperature = defaults.bool(forKey: Key.showCPUTemperature)
        showGPUTemperature = defaults.bool(forKey: Key.showGPUTemperature)
        showSoCTemperature = defaults.bool(forKey: Key.showSoCTemperature)
        let refresh = defaults.integer(forKey: Key.menuBarRefreshSeconds)
        menuBarRefreshSeconds = Self.refreshOptions.contains(refresh) ? refresh : 2
        refreshLoginItem()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemMessage = nil
        } catch {
            loginItemMessage = error.localizedDescription
        }
        refreshLoginItem()
    }

    func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        if status == .requiresApproval {
            loginItemMessage = "Allow MacPulse in System Settings › General › Login Items."
        }
    }

    private func store(_ value: Bool, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?()
    }
}

import Foundation

enum ThermalPressure: UInt64, Sendable {
    case nominal = 0, moderate, heavy, trapping, sleeping

    var title: String {
        switch self {
        case .nominal: "Nominal"
        case .moderate: "Moderate"
        case .heavy: "Heavy"
        case .trapping: "Trapping"
        case .sleeping: "Sleeping"
        }
    }

    /// The equivalent `ProcessInfo.ThermalState` name, as shown in the dashboard.
    var stateTitle: String {
        switch self {
        case .nominal: "Nominal"
        case .moderate: "Fair"
        case .heavy: "Serious"
        case .trapping, .sleeping: "Critical"
        }
    }
}

/// macOS thermal pressure (`OSThermalPressureLevel`), event-driven via the
/// `com.apple.system.thermalpressurelevel` notification — no polling.
@MainActor
final class ThermalMonitor {
    private(set) var pressure: ThermalPressure?
    var onChange: ((ThermalPressure?) -> Void)?

    private var token: Int32 = NOTIFY_TOKEN_INVALID

    func start() {
        guard token == NOTIFY_TOKEN_INVALID else { return }
        let status = notify_register_dispatch(kOSThermalNotificationPressureLevelName, &token, .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        guard status == NOTIFY_STATUS_OK else {
            token = NOTIFY_TOKEN_INVALID
            return
        }
        refresh()
    }

    func stop() {
        guard token != NOTIFY_TOKEN_INVALID else { return }
        notify_cancel(token)
        token = NOTIFY_TOKEN_INVALID
    }

    private func refresh() {
        var state: UInt64 = 0
        let value = notify_get_state(token, &state) == NOTIFY_STATUS_OK ? ThermalPressure(rawValue: state) : nil
        guard value != pressure else { return }
        pressure = value
        onChange?(value)
    }
}

import AppKit
import SwiftUI

/// How alarming a value is. Shared by the menu bar item and the dashboard so both use the
/// same thresholds and colours.
enum Severity {
    case normal, high, critical

    static func cpu(percent: Int) -> Severity {
        percent >= 90 ? .critical : percent >= 70 ? .high : .normal
    }

    static func memory(_ pressure: MemoryPressure) -> Severity {
        switch pressure {
        case .warning: .high
        case .critical: .critical
        case .normal, .unknown: .normal
        }
    }

    /// Apple Silicon throttles around 105 °C; sustained 85+ °C means heavy load.
    static func temperature(celsius: Int) -> Severity {
        celsius >= 95 ? .critical : celsius >= 85 ? .high : .normal
    }

    static func thermal(_ pressure: ThermalPressure?) -> Severity {
        switch pressure {
        case .moderate: .high
        case .heavy, .trapping, .sleeping: .critical
        case .nominal, nil: .normal
        }
    }

    /// Menu bar colour. `labelColor` resolves against the menu bar's own appearance, so normal
    /// values follow light/dark menu bars exactly like system items.
    var nsColor: NSColor {
        switch self {
        case .normal: .labelColor
        case .high: .systemOrange
        case .critical: .systemRed
        }
    }

    /// Dashboard colour: `normal` when nothing is wrong, orange/red otherwise.
    func color(or normal: Color) -> Color {
        switch self {
        case .normal: normal
        case .high: .orange
        case .critical: .red
        }
    }
}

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

    /// Follows `ProcessInfo.ThermalState`: moderate pressure is "fair" (not a warning),
    /// heavy is "serious", trapping and sleeping are "critical".
    static func thermal(_ pressure: ThermalPressure?) -> Severity {
        switch pressure {
        case .heavy: .high
        case .trapping, .sleeping: .critical
        case .nominal, .moderate, nil: .normal
        }
    }

    /// Menu bar colour, or nil for normal values so the status bar button picks its own title
    /// colour. Any explicit colour, even `labelColor`, stops macOS from dimming the item on the
    /// menu bar of an inactive display.
    var menuBarColor: NSColor? {
        switch self {
        case .normal: nil
        case .high: Self.menuBarTint(.systemOrange)
        case .critical: Self.menuBarTint(.systemRed)
        }
    }

    /// The copy of a status item on an inactive display's menu bar is drawn with a non-vibrant
    /// appearance (`darkAqua`/`aqua`) instead of the menu bar's vibrant one, and composited with
    /// plus-lighter (dark) or plus-darker (light) blending, so pulling the colour towards black or
    /// white dims it there just like the system's own items.
    private static func menuBarTint(_ color: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            switch appearance.name {
            case .vibrantDark, .vibrantLight, .accessibilityHighContrastVibrantDark, .accessibilityHighContrastVibrantLight:
                return color
            default:
                let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return color.blended(withFraction: 0.6, of: dark ? .black : .white) ?? color
            }
        }
    }

    /// Dashboard colour: `normal` when nothing is wrong, yellow/red otherwise.
    func color(or normal: Color) -> Color {
        switch self {
        case .normal: normal
        case .high: Palette.warning
        case .critical: Palette.critical
        }
    }

    /// Status dot colour: green, yellow or red.
    var statusColor: Color { color(or: Palette.positive) }
}

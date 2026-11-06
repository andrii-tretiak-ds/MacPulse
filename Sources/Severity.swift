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

    /// Stand-in for the button's own title colour, used for normal values only when the title also
    /// carries a warning colour: once any run of an attributed title has a colour, AppKit draws the
    /// runs without one at full label brightness on an inactive display instead of dimming them.
    /// Matches the system's dimmed title there (25 % white on dark, 75 % on light).
    static let menuBarNormal = menuBarColor(vibrant: .labelColor) { dark in
        NSColor(white: dark ? 0.25 : 0.75, alpha: 1)
    }

    /// The copy of a status item on an inactive display's menu bar is drawn with a non-vibrant
    /// appearance (`darkAqua`/`aqua`) instead of the menu bar's vibrant one, and composited with
    /// plus-lighter (dark) or plus-darker (light) blending, so pulling the colour towards black or
    /// white dims it there just like the system's own items.
    private static func menuBarTint(_ color: NSColor) -> NSColor {
        menuBarColor(vibrant: color) { dark in
            color.blended(withFraction: 0.6, of: dark ? .black : .white) ?? color
        }
    }

    private static func menuBarColor(vibrant: NSColor, dimmed: @escaping @Sendable (_ dark: Bool) -> NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            switch appearance.name {
            case .vibrantDark, .vibrantLight, .accessibilityHighContrastVibrantDark, .accessibilityHighContrastVibrantLight:
                return vibrant
            default:
                return dimmed(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            }
        }
    }

    /// Orders severities so the most serious problem can be picked.
    var rank: Int {
        switch self {
        case .normal: 0
        case .high: 1
        case .critical: 2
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

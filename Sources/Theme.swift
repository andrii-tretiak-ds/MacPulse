import SwiftUI

/// Dashboard colours. `accent` is the only decorative colour; green, yellow and red are reserved
/// for status and warnings. Greys are the system's semantic label colours, so text matches native
/// dark-mode controls.
enum Palette {
    /// The main accent: change it here to recolour the CPU title, menu bar pills and checkbox.
    static let accent = Color(hex: 0x0A84FF)

    /// Section tints (Apple dark-mode system colours), used only for section names and charts.
    static let cpu = accent
    static let memory = Color(hex: 0xBF5AF2)     // systemPurple
    static let temperature = Color(hex: 0xFF9F0A) // systemOrange
    static let power = Color(hex: 0x66D4CF)       // systemTeal

    static let positive = Color(hex: 0x30D158)
    static let warning = Color(hex: 0xFFD60A)
    static let critical = Color(hex: 0xFF453A)

    static let background = Color(hex: 0x141416)
    static let sectionTitle = Color(nsColor: .secondaryLabelColor)
    static let secondary = Color.white.opacity(0.42)
    static let track = Color.white.opacity(0.1)
    static let pillOff = Color.white.opacity(0.08)
}

/// Dashboard type scale. Every font has fixed-width digits so values do not jitter.
enum Typography {
    static var sectionTitle: Font { .system(size: 12, weight: .medium) }
    static var caption: Font { .system(size: 11).monospacedDigit() }
    static var body: Font { .system(size: 12).monospacedDigit() }
    static var bigValue: Font { .system(size: 22, weight: .semibold).monospacedDigit() }
    static var mediumValue: Font { .system(size: 16, weight: .semibold).monospacedDigit() }
    static var unit: Font { .system(size: 12, weight: .medium).monospacedDigit() }

    /// ≈ -0.02 em at 22 pt.
    static let bigValueTracking: CGFloat = -0.4
}

/// Dashboard geometry.
enum Metrics {
    static let width: CGFloat = 320
    static let padding: CGFloat = 14
    static let sectionSpacing: CGFloat = 13
    /// Between a section's header and its chart, bar or rows.
    static let innerSpacing: CGFloat = 7
    static var contentWidth: CGFloat { width - 2 * padding }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

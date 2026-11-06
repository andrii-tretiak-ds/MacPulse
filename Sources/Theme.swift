import SwiftUI

/// Dashboard colours: neutral greys like the macOS desktop widgets. The only colours are lime,
/// yellow and red, and they always mean status: fine, high, critical. No blue anywhere.
enum Palette {
    /// "Fine": status dots, the memory bar, switches that are on.
    static let positive = Color(hex: 0x8EDB5A)
    static let warning = Color(hex: 0xFFD60A)
    static let critical = Color(hex: 0xFF453A)

    /// Panel fill: the dark Calendar widget's vertical grey gradient, 20 % darker.
    static let backgroundTop = Color(hex: 0x252525)
    static let backgroundBottom = Color(hex: 0x0E0E0E)
    /// Hairline rim: bright along the top and bottom edges, almost invisible on the sides.
    static let rim = LinearGradient(
        stops: [
            .init(color: .white.opacity(0.34), location: 0),
            .init(color: .white.opacity(0.08), location: 0.12),
            .init(color: .white.opacity(0.05), location: 0.5),
            .init(color: .white.opacity(0.08), location: 0.9),
            .init(color: .white.opacity(0.26), location: 1),
        ],
        startPoint: .top, endPoint: .bottom
    )

    static let sectionTitle = Color(nsColor: .secondaryLabelColor)
    static let secondary = Color.white.opacity(0.42)
    static let track = Color.white.opacity(0.1)

    /// Grouped rows in Settings and the segmented controls' track.
    static let group = Color.white.opacity(0.06)
    /// Buttons such as Back and Quit, and the selected segment.
    static let control = Color.white.opacity(0.11)
    static let controlSelected = Color.white.opacity(0.2)
    static let switchOff = Color.white.opacity(0.16)

    /// Muted tile colours behind process initials: grey and dark yellow, lime and red.
    static let badges: [Color] = [
        Color(hex: 0x424248), Color(hex: 0x5E4A2C), Color(hex: 0x46552E), Color(hex: 0x5C3634),
    ]
}

/// Dashboard type scale. Every font has fixed-width digits so values do not jitter.
enum Typography {
    static var sectionTitle: Font { .system(size: 12, weight: .medium) }
    static var caption: Font { .system(size: 11).monospacedDigit() }
    static var body: Font { .system(size: 12).monospacedDigit() }
    static var bigValue: Font { .system(size: 22, weight: .semibold).monospacedDigit() }
    static var mediumValue: Font { .system(size: 16, weight: .semibold).monospacedDigit() }
    static var unit: Font { .system(size: 12, weight: .medium).monospacedDigit() }
    /// Dashboard status line and the "Top processes" header.
    static var headline: Font { .system(size: 13, weight: .semibold) }
    static var row: Font { .system(size: 13).monospacedDigit() }
    static var screenTitle: Font { .system(size: 15, weight: .bold) }
    /// Uppercase group labels in Settings, e.g. "SHOW IN MENU BAR".
    static var groupLabel: Font { .system(size: 11, weight: .semibold) }

    /// ≈ -0.02 em at 22 pt.
    static let bigValueTracking: CGFloat = -0.4
}

/// Dashboard geometry.
enum Metrics {
    static let width: CGFloat = 320
    static let padding: CGFloat = 16
    /// Panel corner radius, matching the desktop widgets.
    static let cornerRadius: CGFloat = 22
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

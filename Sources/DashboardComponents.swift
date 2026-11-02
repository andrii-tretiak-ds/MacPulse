import SwiftUI

// MARK: - Text

/// Small grey section name.
struct SectionTitle: View {
    let text: String
    let tint: Color

    init(_ text: String, tint: Color = Palette.sectionTitle) {
        self.text = text
        self.tint = tint
    }

    var body: some View {
        Text(text).font(Typography.sectionTitle).foregroundStyle(tint)
    }
}

/// Secondary 12 pt caption.
struct Subtitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Typography.caption).foregroundStyle(Palette.secondary)
    }
}

/// Coloured dot plus label, e.g. "● Pressure normal".
struct StatusDot: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(Typography.caption).foregroundStyle(Palette.sectionTitle)
        }
    }
}

// MARK: - Bars

/// Thin usage bar. Updates without animation: an animation re-renders every frame of its duration
/// (up to 120 Hz) after each 2 s sample, which was most of the dashboard's CPU cost.
struct UsageBar: View {
    let fraction: Double
    var tint: Color = Palette.accent

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).fill(Palette.track)
                RoundedRectangle(cornerRadius: 3)
                    .fill(tint)
                    .frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Controls

/// On/off capsule for a menu bar metric, filled with the accent when on (like Control Center).
struct MetricPill: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(isOn ? Color.white : Palette.sectionTitle)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(isOn ? Palette.accent : Palette.pillOff))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(isOn ? "Hide \(title) from the menu bar" : "Show \(title) in the menu bar")
    }
}

// MARK: - Layout

/// Left-to-right layout that wraps to a new row when the next view does not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = arrange(width: bounds.width, subviews).positions
        for (subview, position) in zip(subviews, positions) {
            subview.place(at: CGPoint(x: bounds.minX + position.x, y: bounds.minY + position.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (positions: [CGPoint], size: CGSize) {
        var positions: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (positions, CGSize(width: maxX, height: y + rowHeight))
    }
}

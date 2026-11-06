import SwiftUI

// MARK: - Text

/// Small grey section name with an optional SF Symbol, like the section headers in System Settings.
struct SectionTitle: View {
    let text: String
    let symbol: String?

    init(_ text: String, symbol: String? = nil) {
        self.text = text
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 14)
            }
            Text(text).font(Typography.sectionTitle)
        }
        .foregroundStyle(Palette.sectionTitle)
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
    var tint: Color = Palette.positive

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

/// On/off switch drawn like the system one, lime when on: SwiftUI's `.switch` style ignores
/// `.tint` on older macOS and would fall back to the blue accent.
struct StatusSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { isOn.toggle() }
        } label: {
            Capsule()
                .fill(isOn ? Palette.positive : Palette.switchOff)
                .frame(width: 38, height: 22)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                        .padding(2)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}

/// Grey segmented control: the selected segment is a lighter grey, never the blue accent.
struct GreySegmented<Value: Hashable>: View {
    let options: [(title: String, value: Value)]
    @Binding var selection: Value
    var fillsWidth = false
    var height: CGFloat = 24

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(selected ? Color.white : Palette.sectionTitle)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: fillsWidth ? .infinity : nil)
                        .frame(height: height - 4)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(selected ? Palette.controlSelected : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.group))
    }
}

/// Rounded tile with the first letter of a process name, in one of the muted badge colours. The
/// colour is derived from the name, so a process keeps its colour between samples.
struct ProcessBadge: View {
    let name: String

    var body: some View {
        let letter = name.first.map { String($0).uppercased() } ?? "?"
        let seed = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        Text(letter)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.badges[seed % Palette.badges.count]))
    }
}

// MARK: - Settings groups

/// Uppercase grey label above a settings group.
struct GroupLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(Typography.groupLabel)
            .foregroundStyle(Palette.sectionTitle)
            .padding(.leading, 4)
    }
}

/// Rounded box of rows separated by inset hairlines, like grouped rows in System Settings.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.group))
    }
}

/// Title, optional caption and a switch.
struct SwitchRow: View {
    let title: String
    var caption: String?
    @Binding var isOn: Bool
    var showsDivider = false

    var body: some View {
        VStack(spacing: 0) {
            if showsDivider { Divider().padding(.leading, 12) }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Typography.row)
                    if let caption { Subtitle(caption) }
                }
                Spacer(minLength: 0)
                StatusSwitch(isOn: $isOn)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, caption == nil ? 9 : 7)
        }
    }
}

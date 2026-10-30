import SwiftUI

/// Expanded statistics shown when the menu bar item is clicked.
struct DashboardView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            cpuSection
            Divider()
            memorySection
            Divider()
            temperatureSection
            Divider()
            powerSection
            Divider()
            processSection
            Divider()
            menuBarSection
            footer
        }
        .padding(14)
        .frame(width: 300)
        .monospacedDigit()
    }

    // MARK: Sections

    private var cpuSection: some View {
        let cpu = monitor.cpu
        let severity = cpu.map { Severity.cpu(percent: percentValue($0.total)) } ?? .normal
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(symbol: "cpu", title: "CPU", tint: .blue) {
                Text(percent(cpu?.total)).font(.headline).foregroundStyle(severity.color(or: .primary))
            }
            UsageBar(fraction: cpu?.total ?? 0, color: severity.color(or: .blue))
            HStack {
                Caption("P-cores \(percent(cpu?.performance))")
                Spacer()
                Caption("E-cores \(percent(cpu?.efficiency))")
            }
        }
    }

    private var memorySection: some View {
        let memory = monitor.memory
        let severity = Severity.memory(memory?.pressure ?? .unknown)
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(symbol: "memorychip", title: "Memory", tint: .purple) {
                Text(memory.map { "\(gigabytes($0.used)) / \(gigabytes($0.total)) GB" } ?? "–").font(.headline)
            }
            UsageBar(fraction: memory?.usedFraction ?? 0, color: severity.color(or: .purple))
            HStack {
                Caption("\(percent(memory?.usedFraction)) used")
                Spacer()
                StatusBadge(text: "Pressure \(memory?.pressure.title ?? "–")", color: severity.color(or: .green))
                Spacer()
                Caption("Swap \(memory?.swapUsed.map { gigabytes($0) + " GB" } ?? "N/A")")
            }
        }
    }

    private var temperatureSection: some View {
        let temperature = monitor.temperature
        let thermal = monitor.thermalPressure
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(symbol: "thermometer.medium", title: "Temperature", tint: .orange) {
                StatusBadge(text: thermal.map { "Thermal \($0.title)" } ?? "Thermal N/A",
                            color: Severity.thermal(thermal).color(or: .green))
                    .help("macOS thermal pressure level")
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                TemperatureRow(title: "CPU", value: temperature.cpu,
                               detail: "P \(celsius(temperature.performanceCores)) · E \(celsius(temperature.efficiencyCores))")
                TemperatureRow(title: "GPU", value: temperature.gpu, detail: nil)
                TemperatureRow(title: "SoC die", value: temperature.soc, detail: nil)
            }
        }
    }

    private var powerSection: some View {
        let power = monitor.power
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(symbol: "bolt.fill", title: "Power", tint: .yellow) {
                Text(power?.systemWatts.map { String(format: "%.1f W", $0) } ?? (power == nil ? "–" : "N/A"))
                    .font(.headline)
                    .help("Whole-system power draw (SMC PSTR)")
            }
            HStack(spacing: 6) {
                Image(systemName: "fan").foregroundStyle(.secondary)
                if let power, !power.hasFans {
                    Caption("Fanless")
                } else if let fans = power?.fans, !fans.isEmpty {
                    Caption(fans.map { "\(Int($0.rpm.rounded()))" }.joined(separator: " · ") + " rpm")
                    Spacer()
                    if let fraction = fanLoad(fans) { Caption("\(percent(fraction)) of max") }
                } else {
                    Caption(power == nil ? "–" : "N/A")
                }
            }
        }
    }

    private var processSection: some View {
        let processes = monitor.processes
        return VStack(alignment: .leading, spacing: 6) {
            SectionHeader(symbol: "list.bullet.rectangle", title: "Top processes", tint: .teal) {
                Caption("your processes")
                    .help(processHelp(processes))
            }
            HStack(alignment: .top, spacing: 14) {
                ProcessColumn(title: "CPU", rows: processes?.topCPU.map { ($0.name, $0.cpu.map { percent($0) } ?? "–") })
                ProcessColumn(title: "Memory", rows: processes?.topMemory.map { ($0.name, megabytes($0.memory)) })
            }
        }
    }

    private var menuBarSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Caption("SHOW IN MENU BAR")
                Spacer()
                Picker("Refresh", selection: $preferences.menuBarRefreshSeconds) {
                    Text("2 s").tag(2)
                    Text("5 s").tag(5)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 80)
                .help("Menu bar refresh interval. 5 s redraws the menu bar less often and uses less CPU.")
            }
            HStack(spacing: 6) {
                MetricChip(symbol: "cpu", title: "CPU", isOn: $preferences.showCPU)
                MetricChip(symbol: "memorychip", title: "RAM", isOn: $preferences.showMemory)
                MetricChip(symbol: "thermometer.medium", title: "CPU°", isOn: $preferences.showCPUTemperature)
                MetricChip(symbol: "display", title: "GPU°", isOn: $preferences.showGPUTemperature)
                MetricChip(symbol: "square.grid.3x3", title: "SoC°", isOn: $preferences.showSoCTemperature)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Launch at login", isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { preferences.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .controlSize(.small)
            if let message = preferences.loginItemMessage {
                Caption(message).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Formatting

    private func percentValue(_ fraction: Double) -> Int {
        Int((fraction * 100).rounded())
    }

    private func percent(_ fraction: Double?) -> String {
        fraction.map { "\(percentValue($0))%" } ?? "–"
    }

    private func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    private func megabytes(_ bytes: UInt64) -> String {
        let megabytes = Double(bytes) / 1_048_576
        return megabytes >= 1024 ? String(format: "%.1f GB", megabytes / 1024) : "\(Int(megabytes.rounded())) MB"
    }

    private func fanLoad(_ fans: [FanReading]) -> Double? {
        let fractions = fans.compactMap { fan in fan.maximumRPM.map { fan.rpm / $0 } }
        return fractions.max()
    }

    private func processHelp(_ processes: ProcessSample?) -> String {
        let hidden = processes.map { " (\($0.hiddenCount) hidden)" } ?? ""
        return "System processes of other users\(hidden), e.g. WindowServer or fseventsd, are not visible without administrator rights."
    }

    private func celsius(_ value: TemperatureValue) -> String {
        switch value {
        case .pending: "–"
        case .unavailable: "N/A"
        case .reading(let reading): "\(Int(reading.average.rounded()))°"
        }
    }
}

// MARK: - Components

private struct SectionHeader<Trailing: View>: View {
    let symbol: String
    let title: String
    let tint: Color
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 18)
            Text(title).font(.headline)
            Spacer()
            trailing
        }
    }
}

private struct Caption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}

/// A plain capsule bar: always coloured (system progress bars turn grey in an inactive popover)
/// and cheaper to draw.
private struct UsageBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule()
                    .fill(color.gradient)
                    .frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 6)
    }
}

private struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.caption).foregroundStyle(color)
        }
    }
}

/// One temperature line in the grid; unavailable sensors show N/A with the reason underneath.
private struct TemperatureRow: View {
    let title: String
    let value: TemperatureValue
    let detail: String?

    var body: some View {
        GridRow {
            Text(title)
            Text(detail ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            switch value {
            case .pending:
                Text("")
                Text("–").gridColumnAlignment(.trailing)
            case .unavailable:
                Text("")
                Text("N/A").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            case .reading(let reading):
                let maximum = Int(reading.maximum.rounded())
                Text("max \(maximum)°")
                    .font(.caption)
                    .foregroundStyle(Severity.temperature(celsius: maximum).color(or: .secondary))
                    .help("Hottest of \(reading.sensorCount) sensors")
                let average = Int(reading.average.rounded())
                Text("\(average)°C")
                    .fontWeight(.medium)
                    .foregroundStyle(Severity.temperature(celsius: average).color(or: .primary))
                    .gridColumnAlignment(.trailing)
            }
        }
        if case .unavailable(let reason) = value {
            GridRow {
                Caption(reason)
                    .fixedSize(horizontal: false, vertical: true)
                    .gridCellColumns(4)
            }
        }
    }
}

/// Three "name … value" rows; "–" placeholders until the first sample arrives.
private struct ProcessColumn: View {
    let title: String
    let rows: [(String, String)]?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Caption(title)
            ForEach(0..<3, id: \.self) { index in
                let row = rows.flatMap { index < $0.count ? $0[index] : nil }
                HStack(spacing: 4) {
                    Text(row?.0 ?? "–").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 2)
                    Text(row?.1 ?? "").foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compact on/off tile for a menu bar metric.
private struct MetricChip: View {
    let symbol: String
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                Text(title).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isOn ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOn ? "Hide \(title) from the menu bar" : "Show \(title) in the menu bar")
    }
}

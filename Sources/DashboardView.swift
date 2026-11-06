import SwiftUI

/// Which list the "Top processes" section shows.
enum ProcessSort: String {
    case cpu, memory
}

/// Expanded statistics shown when the menu bar item is clicked.
///
/// Styled like the dark desktop widgets: grey gradient, hairline rim, grey section names with SF
/// Symbols and large white numbers. Lime, yellow and red are the only colours and always mean status.
/// Sections this Mac cannot report take no space. The footer leads to `SettingsView` in the same panel.
struct DashboardView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var preferences: Preferences
    @AppStorage("dashboardProcessSort") private var processSort: ProcessSort = .cpu
    /// Not persisted: every opening starts on the dashboard.
    @State private var showingSettings = false

    var body: some View {
        Group {
            if showingSettings {
                SettingsView(monitor: monitor, preferences: preferences) { showingSettings = false }
            } else {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    statusHeader
                    cpuSection
                    memorySection
                    temperatureSection
                    powerSection
                    processSection
                    footer
                }
            }
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.width)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .background(background)
        .clipShape(panelShape)
        .overlay(panelShape.strokeBorder(Palette.rim, lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
    }

    private var background: some View {
        LinearGradient(colors: [Palette.backgroundTop, Palette.backgroundBottom], startPoint: .top, endPoint: .bottom)
    }

    // MARK: Status

    /// "● All systems normal", or the most serious current problem in yellow or red.
    private var statusHeader: some View {
        let status = systemStatus
        return HStack(spacing: 7) {
            Circle().fill(status.severity.statusColor).frame(width: 7, height: 7)
            // Yellow or red dot already tells how serious; the title stays short.
            Text(status.title).font(Typography.headline).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 8)
            Text(MacModel.summary).font(Typography.caption).foregroundStyle(Palette.sectionTitle).lineLimit(1)
        }
    }

    private var systemStatus: (title: String, severity: Severity) {
        var issues: [(title: String, severity: Severity)] = []
        if let cpu = monitor.cpu {
            issues.append(("High CPU load", .cpu(percent: Int((cpu.total * 100).rounded()))))
        }
        if let pressure = monitor.memory?.pressure {
            issues.append(("Memory pressure", .memory(pressure)))
        }
        let temperature = monitor.temperature
        let hottest = [temperature.cpu, temperature.gpu, temperature.soc]
            .compactMap { $0.reading.map { Int($0.average.rounded()) } }.max()
        if let hottest { issues.append(("Running hot", .temperature(celsius: hottest))) }
        if let thermal = monitor.thermalPressure {
            issues.append(("Thermal pressure", .thermal(thermal)))
        }
        return issues.filter { $0.severity != .normal }.max { $0.severity.rank < $1.severity.rank }
            ?? ("All systems normal", .normal)
    }

    // MARK: CPU

    private var cpuSection: some View {
        let cpu = monitor.cpu
        let cores = [
            cpu?.performance.map { "P-cores \(percent($0))" },
            cpu?.efficiency.map { "E-cores \(percent($0))" },
        ].compactMap { $0 }
        return HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                SectionTitle("CPU", symbol: "cpu")
                if !cores.isEmpty { Subtitle(cores.joined(separator: " · ")) }
            }
            Spacer(minLength: 8)
            bigValue(cpu.map { percent($0.total) } ?? "–")
        }
    }

    // MARK: Memory

    private var memorySection: some View {
        let memory = monitor.memory
        let used = memory.map { String(format: "%.1f", gigabytes($0.used)) } ?? "–"
        let total = memory.map { " / \(Int(gigabytes($0.total).rounded())) GB" } ?? ""
        return VStack(alignment: .leading, spacing: Metrics.innerSpacing) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    SectionTitle("Memory", symbol: "memorychip")
                    if let swap = memory?.swapUsed {
                        Subtitle("Swap \(String(format: "%.1f", gigabytes(swap))) GB")
                    }
                }
                Spacer(minLength: 8)
                Text(used).font(Typography.bigValue).tracking(Typography.bigValueTracking)
                    + Text(total).font(Typography.unit).foregroundColor(Palette.sectionTitle)
            }
            UsageBar(fraction: memory?.usedFraction ?? 0,
                     tint: Severity.memory(memory?.pressure ?? .unknown).statusColor)
            if let pressure = memory?.pressure, pressure != .unknown {
                StatusDot(text: "Pressure \(pressure.title.lowercased())",
                          color: Severity.memory(pressure).statusColor)
            }
        }
    }

    // MARK: Temperature

    @ViewBuilder
    private var temperatureSection: some View {
        let temperature = monitor.temperature
        let thermal = monitor.thermalPressure
        // Unavailable sensors are dropped; pending ones keep their column with a placeholder.
        let columns = [("CPU", temperature.cpu), ("GPU", temperature.gpu), ("SoC", temperature.soc)]
            .filter { if case .unavailable = $0.1 { false } else { true } }

        if !columns.isEmpty || thermal != nil {
            VStack(alignment: .leading, spacing: Metrics.innerSpacing) {
                HStack {
                    SectionTitle("Temperature", symbol: "thermometer.medium")
                    Spacer()
                    if let thermal {
                        StatusDot(text: thermal.stateTitle, color: Severity.thermal(thermal).statusColor)
                            .help("macOS thermal state")
                    }
                }
                if !columns.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(columns, id: \.0) { name, value in
                            temperatureTile(name, value)
                        }
                    }
                }
            }
        }
    }

    /// One sensor family on a light tile: name, average, hottest sensor.
    private func temperatureTile(_ name: String, _ value: TemperatureValue) -> some View {
        let reading = value.reading
        let average = reading.map { Int($0.average.rounded()) }
        let maximum = reading.map { Int($0.maximum.rounded()) }
        return VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Typography.caption).foregroundStyle(Palette.sectionTitle)
            Text(average.map { "\($0)°" } ?? "–")
                .font(Typography.mediumValue)
                .foregroundColor(average.map { Severity.temperature(celsius: $0).color(or: .white) } ?? .white)
            Subtitle(maximum.map { "max \($0)°" } ?? " ")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.group))
        .help(reading.map { "\(name): average of \($0.sensorCount) sensors, hottest \(maximum ?? 0) °C" } ?? name)
    }

    // MARK: Power

    @ViewBuilder
    private var powerSection: some View {
        let power = monitor.power
        // Hidden only when this Mac reports neither power draw nor fans.
        if !(power.map { $0.systemWatts == nil && !$0.hasFans } ?? false) {
            let watts = power?.systemWatts.map { String(format: "%.1f W", $0) } ?? "–"
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    SectionTitle("Power", symbol: "bolt.fill")
                    if let fans = fanText(power) { Subtitle(fans) }
                }
                Spacer(minLength: 8)
                Text(watts).font(Typography.mediumValue)
                    .help("Whole-system power draw (SMC PSTR)")
            }
        }
    }

    private func fanText(_ power: PowerSample?) -> String? {
        guard let power else { return nil }
        guard power.hasFans else { return "Fans off" }
        guard !power.fans.isEmpty else { return nil }
        let fastest = power.fans.map(\.rpm).max() ?? 0
        return fastest < 100 ? "Fans off" : "Fans \(Int(fastest.rounded()))\u{2009}rpm"
    }

    // MARK: Processes

    private var processSection: some View {
        let processes = monitor.processes
        let rows: [(String, String)]? = switch processSort {
        case .cpu: processes?.topCPU.map { ($0.name, $0.cpu.map { percent($0) } ?? "–") }
        case .memory: processes?.topMemory.map { ($0.name, megabytes($0.memory)) }
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Top processes").font(Typography.headline).help(processHelp(processes))
                Spacer()
                GreySegmented(
                    options: [("CPU", ProcessSort.cpu), ("Memory", ProcessSort.memory)],
                    selection: $processSort
                )
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<3, id: \.self) { index in
                    processRow(rows.flatMap { index < $0.count ? $0[index] : nil })
                }
            }
        }
    }

    /// Initial tile, "App · Type" with the type in grey, and the value on the right.
    private func processRow(_ row: (name: String, value: String)?) -> some View {
        let parts = row.map { ProcessName.display($0.name).components(separatedBy: " · ") } ?? []
        let app = parts.first ?? "–"
        let detail = parts.dropFirst().joined(separator: " · ")
        return HStack(spacing: 10) {
            ProcessBadge(name: app).opacity(row == nil ? 0 : 1)
            (Text(app) + Text(detail.isEmpty ? "" : " · \(detail)").foregroundColor(Palette.secondary))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Text(row?.value ?? "").foregroundStyle(Palette.sectionTitle)
        }
        .font(Typography.row)
        .help(row?.name ?? "")
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Button {
                showingSettings = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape").frame(width: 16)
                    Text("Settings")
                    Spacer()
                    Text("Menu bar · \(preferences.menuBarRefreshSeconds) s")
                        .foregroundStyle(Palette.secondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                }
                .font(Typography.row)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.group))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)
            // ⌘Q also works on this page, as in Settings.
            .background(Button("") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q").hidden())
        }
    }

    // MARK: Helpers

    /// No `.contentTransition(.numericText())`: its blur is rasterised on the CPU every frame and was
    /// the main cost of an open dashboard (~14 % of a core).
    private func bigValue(_ text: String) -> Text {
        Text(text).font(Typography.bigValue).tracking(Typography.bigValueTracking)
    }

    private func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    private func gigabytes(_ bytes: UInt64) -> Double {
        Double(bytes) / 1_073_741_824
    }

    private func megabytes(_ bytes: UInt64) -> String {
        let megabytes = Double(bytes) / 1_048_576
        return megabytes >= 1024 ? String(format: "%.1f GB", megabytes / 1024) : "\(Int(megabytes.rounded())) MB"
    }

    private func processHelp(_ processes: ProcessSample?) -> String {
        let hidden = processes.map { " (\($0.hiddenCount) hidden)" } ?? ""
        return "Only your processes: system processes of other users\(hidden), e.g. WindowServer, are not visible without administrator rights."
    }
}

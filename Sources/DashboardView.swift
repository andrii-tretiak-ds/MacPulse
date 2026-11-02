import SwiftUI

/// Which list the "Top processes" section shows.
enum ProcessSort: String {
    case cpu, memory
}

/// Expanded statistics shown when the menu bar item is clicked.
///
/// Quiet native layout: grey section names, large white numbers, one accent colour, no dividers
/// except above the footer. Sections this Mac cannot report take no space.
struct DashboardView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var preferences: Preferences
    @AppStorage("dashboardProcessSort") private var processSort: ProcessSort = .cpu

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
            cpuSection
            memorySection
            temperatureSection
            powerSection
            processSection
            footer
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.width)
        .foregroundStyle(.white)
        .background(Palette.background)
        .environment(\.colorScheme, .dark)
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
                SectionTitle("CPU", tint: Palette.cpu)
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
                    SectionTitle("Memory", tint: Palette.memory)
                    if let swap = memory?.swapUsed {
                        Subtitle("Swap \(String(format: "%.1f", gigabytes(swap))) GB")
                    }
                }
                Spacer(minLength: 8)
                Text(used).font(Typography.bigValue).tracking(Typography.bigValueTracking)
                    + Text(total).font(Typography.unit).foregroundColor(Palette.sectionTitle)
            }
            UsageBar(fraction: memory?.usedFraction ?? 0, tint: Palette.memory)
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
                    SectionTitle("Temperature", tint: Palette.temperature)
                    Spacer()
                    if let thermal {
                        StatusDot(text: thermal.stateTitle, color: Severity.thermal(thermal).statusColor)
                            .help("macOS thermal state")
                    }
                }
                if !columns.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(columns, id: \.0) { name, value in
                            temperatureColumn(name, value)
                                .frame(width: Metrics.contentWidth / 3, alignment: .leading)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private func temperatureColumn(_ name: String, _ value: TemperatureValue) -> some View {
        let reading = value.reading
        let average = reading.map { Int($0.average.rounded()) }
        let maximum = reading.map { Int($0.maximum.rounded()) }
        let text = average.map { "\($0)°" } ?? "–"
        return VStack(alignment: .leading, spacing: 1) {
            Text(text)
                .font(Typography.mediumValue)
                .foregroundColor(average.map { Severity.temperature(celsius: $0).color(or: .white) } ?? .white)
            Subtitle(maximum.map { "\(name) · max \($0)°" } ?? name)
                .help(reading.map { "Average of \($0.sensorCount) sensors" } ?? "")
        }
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
                    SectionTitle("Power", tint: Palette.power)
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
        case .cpu: processes?.topCPU.map { (ProcessName.display($0.name), $0.cpu.map { percent($0) } ?? "–") }
        case .memory: processes?.topMemory.map { (ProcessName.display($0.name), megabytes($0.memory)) }
        }
        return VStack(alignment: .leading, spacing: Metrics.innerSpacing) {
            HStack {
                SectionTitle("Top processes").help(processHelp(processes))
                Spacer()
                Picker("Sort", selection: Binding(
                    get: { processSort },
                    set: { newValue in withAnimation(.easeOut(duration: 0.2)) { processSort = newValue } }
                )) {
                    Text("CPU").tag(ProcessSort.cpu)
                    Text("Memory").tag(ProcessSort.memory)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    let row = rows.flatMap { index < $0.count ? $0[index] : nil }
                    HStack(spacing: 12) {
                        Text(row?.0 ?? "–").lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        Text(row?.1 ?? "").foregroundStyle(Palette.sectionTitle)
                    }
                    .font(Typography.body)
                }
            }
            .id(processSort)
            .transition(.opacity)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack {
                SectionTitle("Menu bar")
                Spacer()
                Button {
                    preferences.menuBarRefreshSeconds = preferences.menuBarRefreshSeconds == 2 ? 5 : 2
                } label: {
                    Text("Refresh \(preferences.menuBarRefreshSeconds) s")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Menu bar refresh interval; click to switch. 5 s redraws the menu bar less often and uses less CPU.")
            }
            FlowLayout(spacing: 5) {
                MetricPill(title: "CPU", isOn: $preferences.showCPU)
                MetricPill(title: "RAM", isOn: $preferences.showMemory)
                MetricPill(title: "CPU°", isOn: $preferences.showCPUTemperature)
                MetricPill(title: "GPU°", isOn: $preferences.showGPUTemperature)
                MetricPill(title: "SoC°", isOn: $preferences.showSoCTemperature)
            }
            HStack {
                Toggle(isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { preferences.setLaunchAtLogin($0) }
                )) {
                    Text("Launch at login")
                }
                .toggleStyle(.checkbox)
                .tint(Palette.accent)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .controlSize(.small)
            if let message = preferences.loginItemMessage {
                Subtitle(message).fixedSize(horizontal: false, vertical: true)
            }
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

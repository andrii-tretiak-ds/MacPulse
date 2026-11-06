import SwiftUI

/// Second page of the dashboard panel: menu bar metrics, refresh interval, launch at login, Quit.
/// Laid out like grouped System Settings rows.
struct SettingsView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var preferences: Preferences
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            VStack(alignment: .leading, spacing: 6) {
                GroupLabel("Show in menu bar")
                SettingsGroup {
                    SwitchRow(title: "CPU usage", caption: now(cpu), isOn: $preferences.showCPU)
                    SwitchRow(title: "Memory usage", caption: now(memory),
                              isOn: $preferences.showMemory, showsDivider: true)
                    SwitchRow(title: "CPU temperature", caption: temperature(monitor.temperature.cpu),
                              isOn: $preferences.showCPUTemperature, showsDivider: true)
                    SwitchRow(title: "GPU temperature", caption: temperature(monitor.temperature.gpu),
                              isOn: $preferences.showGPUTemperature, showsDivider: true)
                    SwitchRow(title: "SoC temperature", caption: temperature(monitor.temperature.soc),
                              isOn: $preferences.showSoCTemperature, showsDivider: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                GroupLabel("Refresh interval")
                GreySegmented(
                    options: Preferences.refreshOptions.map { ("\($0) s", $0) },
                    selection: $preferences.menuBarRefreshSeconds,
                    fillsWidth: true, height: 30
                )
                .help("How often the menu bar updates. Longer intervals use less CPU; the dashboard always updates every 2 s.")
            }

            VStack(alignment: .leading, spacing: 6) {
                GroupLabel("General")
                SettingsGroup {
                    SwitchRow(title: "Launch at login", isOn: Binding(
                        get: { preferences.launchAtLogin },
                        set: { preferences.setLaunchAtLogin($0) }
                    ))
                }
                if let message = preferences.loginItemMessage {
                    Subtitle(message)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 4)
                }
            }

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                HStack {
                    Text("Quit").font(Typography.row)
                    Spacer()
                    Text("⌘Q").font(Typography.row).foregroundStyle(Palette.sectionTitle)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.control))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.control))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)
            .help("Back")
            Text("Settings").font(Typography.screenTitle)
        }
    }

    // MARK: Live values for the captions

    private var cpu: String? {
        monitor.cpu.map { "\(Int(($0.total * 100).rounded()))%" }
    }

    private var memory: String? {
        monitor.memory.map { String(format: "%.1f GB", Double($0.used) / 1_073_741_824) }
    }

    private func temperature(_ value: TemperatureValue) -> String {
        if case .unavailable = value { return "Not available on this Mac" }
        return now(value.reading.map { "\(Int($0.average.rounded()))°" })
    }

    private func now(_ value: String?) -> String {
        value.map { "Now \($0)" } ?? "Now –"
    }
}

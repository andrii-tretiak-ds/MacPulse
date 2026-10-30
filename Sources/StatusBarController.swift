import AppKit
import SwiftUI

/// The menu bar item: an attributed title with SF Symbol icons, where values switch from the
/// native menu bar colour to orange/red only when they are high. Clicking it opens the dashboard
/// in a popover.
///
/// AppKit rather than `MenuBarExtra`, because MenuBarExtra renders its label as a monochrome
/// template and drops all colours.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    /// Everything the title depends on; the title is rebuilt only when this changes.
    private struct Content: Equatable {
        var summary: MenuBarSummary
        var visibility: Visibility
    }

    private static let figureSpace = "\u{2007}"

    private let monitor: SystemMonitor
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    private lazy var icons: [String: NSTextAttachment] = [:]
    private var content: Content?

    init(monitor: SystemMonitor) {
        self.monitor = monitor
        super.init()

        popover.behavior = .transient
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        monitor.onMenuBarChange = { [weak self] in self?.update() }
        update()
    }

    // MARK: Popover

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let button = statusItem.button else { return }
        // An accessory app must activate, or the transient popover never becomes key and
        // does not close when clicking elsewhere.
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        // Created per opening and released on close, so the SwiftUI hierarchy (~15 MB) does not
        // stay resident while only the menu bar item is visible.
        let hosting = NSHostingController(rootView: DashboardView(monitor: monitor, preferences: monitor.preferences))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverWillShow(_ notification: Notification) {
        monitor.setDashboardVisible(true)
    }

    func popoverDidClose(_ notification: Notification) {
        monitor.setDashboardVisible(false)
        popover.contentViewController = nil
    }

    // MARK: Title

    private struct Visibility: Equatable {
        var cpu, memory, cpuTemperature, gpuTemperature, socTemperature: Bool
    }

    private func update() {
        let preferences = monitor.preferences
        let visibility = Visibility(
            cpu: preferences.showCPU, memory: preferences.showMemory,
            cpuTemperature: preferences.showCPUTemperature, gpuTemperature: preferences.showGPUTemperature,
            socTemperature: preferences.showSoCTemperature
        )
        let newContent = Content(summary: monitor.menuBarSummary, visibility: visibility)
        guard newContent != content, let button = statusItem.button else { return }
        if newContent.visibility != content?.visibility { updateLength(for: visibility) }
        content = newContent

        let (title, descriptions) = makeTitle(newContent.summary, visibility)
        if title.length == 0 {
            button.attributedTitle = NSAttributedString()
            button.image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "MacPulse")
        } else {
            button.image = nil
            button.attributedTitle = title
        }
        button.toolTip = descriptions.isEmpty ? "MacPulse" : descriptions.joined(separator: "\n")
        button.setAccessibilityLabel(descriptions.joined(separator: ", "))
    }

    /// A fixed width sized for the widest possible values: with a variable length every value change
    /// would relayout the whole menu bar. Recomputed only when the set of visible metrics changes.
    private func updateLength(for visibility: Visibility) {
        guard let button = statusItem.button else { return }
        let totalGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
        var widest = MenuBarSummary()
        widest.cpuPercent = 100
        widest.memoryUsedGB = max(totalGB, 10)
        widest.cpuTemperature = .celsius(100)
        widest.gpuTemperature = .celsius(100)
        widest.socTemperature = .celsius(100)
        let title = makeTitle(widest, visibility).title
        guard title.length > 0 else {
            statusItem.length = NSStatusItem.squareLength
            return
        }
        statusItem.length = NSStatusItem.variableLength
        button.image = nil
        button.attributedTitle = title
        statusItem.length = ceil(button.fittingSize.width)
    }

    private func makeTitle(_ summary: MenuBarSummary, _ visibility: Visibility) -> (title: NSAttributedString, descriptions: [String]) {
        let title = NSMutableAttributedString()
        var descriptions: [String] = []

        func append(symbol: String, value: String, severity: Severity, description: String) {
            if title.length > 0 { title.append(text("  ", .normal)) }
            title.append(icon(symbol, severity))
            title.append(text("\u{2009}" + value, severity))
            descriptions.append(description)
        }

        if visibility.cpu {
            let percent = summary.cpuPercent
            append(symbol: "cpu", value: "\(Self.padded(percent))%",
                   severity: percent.map { Severity.cpu(percent: $0) } ?? .normal,
                   description: "CPU usage \(percent.map { "\($0)%" } ?? "–")")
        }
        if visibility.memory {
            let used = summary.memoryUsedGB
            append(symbol: "memorychip", value: "\(Self.padded(used))GB",
                   severity: Severity.memory(summary.memoryPressure),
                   description: "Memory used \(used.map { "\($0) GB" } ?? "–"), pressure \(summary.memoryPressure.title)")
        }
        let temperatures: [(Bool, MenuBarSummary.Temperature, String, String)] = [
            (visibility.cpuTemperature, summary.cpuTemperature, "thermometer.medium", "CPU"),
            (visibility.gpuTemperature, summary.gpuTemperature, "display", "GPU"),
            (visibility.socTemperature, summary.socTemperature, "square.grid.3x3", "SoC die"),
        ]
        for (visible, temperature, symbol, name) in temperatures where visible {
            switch temperature {
            case .pending:
                append(symbol: symbol, value: "\(Self.figureSpace)–°", severity: .normal, description: "\(name) –")
            case .unavailable:
                append(symbol: symbol, value: "N/A", severity: .normal, description: "\(name) temperature N/A")
            case .celsius(let value):
                append(symbol: symbol, value: "\(Self.padded(value))°", severity: .temperature(celsius: value),
                       description: "\(name) \(value) °C")
            }
        }
        return (title, descriptions)
    }

    private func text(_ string: String, _ severity: Severity) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: severity.nsColor])
    }

    /// Template images inside attributed text are tinted with the run's foreground colour.
    private func icon(_ symbol: String, _ severity: Severity) -> NSAttributedString {
        let attachment = icons[symbol] ?? makeAttachment(symbol)
        icons[symbol] = attachment
        let string = NSMutableAttributedString(attachment: attachment)
        string.addAttributes([.foregroundColor: severity.nsColor, .font: font], range: NSRange(location: 0, length: string.length))
        return string
    }

    private func makeAttachment(_ symbol: String) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        // Slightly larger than the 13 pt menu bar text so the glyph detail stays legible.
        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize + 1, weight: .medium)
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return attachment }
        image.isTemplate = true
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: (font.capHeight - image.size.height) / 2,
                                   width: image.size.width, height: image.size.height)
        return attachment
    }

    /// Pads to two digits with a figure space (same width as a digit) so values keep their
    /// position as they move between 9 and 10.
    private static func padded(_ value: Int?) -> String {
        guard let value else { return figureSpace + "–" }
        return value < 10 ? figureSpace + "\(value)" : "\(value)"
    }
}

import AppKit
import SwiftUI

/// The menu bar item: plain text such as "10% · 19 GB · 39°" on the system menu bar background,
/// where values switch from the native menu bar colour to orange/red only when they are high.
/// Clicking it opens the dashboard in a popover.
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
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private var content: Content?
    private var outsideClickMonitor: Any?
    private var occlusionObserver: NSObjectProtocol?
    private var itemVisible = true
    private var isFadingOut = false

    init(monitor: SystemMonitor) {
        self.monitor = monitor
        super.init()

        popover.behavior = .transient
        // Opens instantly; closing fades out instead (see `popoverShouldClose`).
        popover.animates = false
        // The dashboard is designed dark-only; this keeps the popover chrome dark too.
        popover.appearance = NSAppearance(named: .darkAqua)
        // No arrow, like the system menu bar panels (Control Center, Wi-Fi) since macOS 26: the arrow
        // is drawn by the popover's Liquid Glass, which stays light grey next to the dark dashboard.
        // Private key, so only set when the popover still understands it.
        if popover.responds(to: NSSelectorFromString("setShouldHideAnchor:")) {
            popover.setValue(true, forKey: "shouldHideAnchor")
        }
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
        }
        monitor.onMenuBarChange = { [weak self] in self?.update() }
        observeVisibility()
        update()
    }

    /// Skips redraws (and lets the monitor stop menu bar sampling) while the item cannot be seen:
    /// full-screen apps, an auto-hidden menu bar, or overflow behind the notch.
    private func observeVisibility() {
        guard let window = statusItem.button?.window else { return }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.visibilityChanged() }
        }
    }

    private func visibilityChanged() {
        guard let window = statusItem.button?.window else { return }
        let visible = window.occlusionState.contains(.visible)
        guard visible != itemVisible else { return }
        itemVisible = visible
        monitor.setMenuBarVisible(visible)
        if visible { update() }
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
        // macOS 14+ may decline the activation request, and then `.transient` never sees the outside
        // click. A global monitor (no permission needed for mouse events) closes it reliably.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
    }

    /// Every close request (outside click, the status item, `.transient`) lands here: fade the
    /// popover out first, then close it for real. `close()` does not consult the delegate.
    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        fadeOutAndClose()
        return false
    }

    private func fadeOutAndClose() {
        guard !isFadingOut else { return }
        guard let window = popover.contentViewController?.view.window else {
            popover.close()
            return
        }
        isFadingOut = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.finishFadeOut() }
        }
    }

    private func finishFadeOut() {
        let window = popover.contentViewController?.view.window
        popover.close()
        window?.alphaValue = 1
        isFadingOut = false
    }

    func popoverWillShow(_ notification: Notification) {
        monitor.setDashboardVisible(true)
    }

    func popoverDidClose(_ notification: Notification) {
        monitor.setDashboardVisible(false)
        popover.contentViewController = nil
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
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
        guard itemVisible, newContent != content, let button = statusItem.button else { return }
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

        func append(_ value: String, severity: Severity, description: String) {
            if title.length > 0 { title.append(text(" · ", .normal)) }
            title.append(text(value, severity))
            descriptions.append(description)
        }

        if visibility.cpu {
            let percent = summary.cpuPercent
            append("\(Self.padded(percent))%",
                   severity: percent.map { Severity.cpu(percent: $0) } ?? .normal,
                   description: "CPU usage \(percent.map { "\($0)%" } ?? "–")")
        }
        if visibility.memory {
            let used = summary.memoryUsedGB
            append("\(Self.padded(used)) GB",
                   severity: Severity.memory(summary.memoryPressure),
                   description: "Memory used \(used.map { "\($0) GB" } ?? "–"), pressure \(summary.memoryPressure.title)")
        }
        let temperatures: [(Bool, MenuBarSummary.Temperature, String)] = [
            (visibility.cpuTemperature, summary.cpuTemperature, "CPU"),
            (visibility.gpuTemperature, summary.gpuTemperature, "GPU"),
            (visibility.socTemperature, summary.socTemperature, "SoC die"),
        ]
        for (visible, temperature, name) in temperatures where visible {
            switch temperature {
            case .pending:
                append("\(Self.padded(nil))°", severity: .normal, description: "\(name) temperature –")
            case .unavailable:
                append("\(Self.padded(nil))°", severity: .normal, description: "\(name) temperature unavailable")
            case .celsius(let value):
                append("\(Self.padded(value))°", severity: .temperature(celsius: value),
                       description: "\(name) temperature \(value) °C")
            }
        }
        // Any coloured run stops macOS from dimming the uncoloured ones on an inactive display,
        // so in a mixed title the normal values need an explicit colour too.
        let range = NSRange(location: 0, length: title.length)
        var hasColour = false
        title.enumerateAttribute(.foregroundColor, in: range) { value, _, stop in
            if value != nil { hasColour = true; stop.pointee = true }
        }
        if hasColour {
            title.enumerateAttribute(.foregroundColor, in: range) { value, runRange, _ in
                if value == nil { title.addAttribute(.foregroundColor, value: Severity.menuBarNormal, range: runRange) }
            }
        }
        return (title, descriptions)
    }

    private func text(_ string: String, _ severity: Severity) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if let color = severity.menuBarColor { attributes[.foregroundColor] = color }
        return NSAttributedString(string: string, attributes: attributes)
    }

    /// Pads to two digits with a figure space (same width as a digit) so values keep their
    /// position as they move between 9 and 10.
    private static func padded(_ value: Int?) -> String {
        guard let value else { return figureSpace + "–" }
        return value < 10 ? figureSpace + "\(value)" : "\(value)"
    }
}

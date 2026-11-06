import AppKit
import SwiftUI

/// The menu bar item: SF Symbols plus values, such as "[cpu] 10%  [memory chip] 19 GB  [thermometer] 48°",
/// on the system menu bar background. Values switch from the native menu bar colour to orange/red
/// only when they are high; icons always keep the native colour.
/// Clicking it opens the dashboard in a widget-style panel below the item.
///
/// AppKit rather than `MenuBarExtra`, because MenuBarExtra renders its label as a monochrome
/// template and drops all colours.
@MainActor
final class StatusBarController: NSObject {
    /// Everything the title depends on; the title is rebuilt only when this changes.
    private struct Content: Equatable {
        var summary: MenuBarSummary
        var visibility: Visibility
    }

    private static let figureSpace = "\u{2007}"

    private let monitor: SystemMonitor
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = DashboardPanel()
    private var hostingView: DashboardHostingView<DashboardView>?
    private let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    private var content: Content?
    private var outsideClickMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var occlusionObserver: NSObjectProtocol?
    private var itemVisible = true
    private var isFadingOut = false

    init(monitor: SystemMonitor) {
        self.monitor = monitor
        super.init()

        panel.onCancel = { [weak self] in self?.closeDashboard() }

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggleDashboard(_:))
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

    // MARK: Dashboard

    private var isDashboardOpen: Bool { hostingView != nil }

    @objc private func toggleDashboard(_ sender: Any?) {
        // A click during the close fade reopens it.
        if isDashboardOpen, !isFadingOut {
            closeDashboard()
        } else {
            openDashboard()
        }
    }

    private func openDashboard() {
        guard let button = statusItem.button, button.window != nil else { return }
        if isFadingOut { finishFadeOut() }
        // Created per opening and released on close, so the SwiftUI hierarchy (~15 MB) does not
        // stay resident while only the menu bar item is visible.
        let dashboard = DashboardView(monitor: monitor, preferences: monitor.preferences)
        let hosting = DashboardHostingView(rootView: dashboard)
        // Only the intrinsic size: the panel is resized to it explicitly, top edge fixed.
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.onSizeChange = { [weak self] size in self?.resizePanel(to: size) }
        hostingView = hosting
        panel.contentView = hosting

        monitor.setDashboardVisible(true)
        resizePanel(to: hosting.intrinsicContentSize)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        // The pressed look of system menu bar items while their panel is open. Deferred because the
        // button resets its highlight when the click that opened the panel finishes tracking.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isDashboardOpen, !self.isFadingOut else { return }
            self.statusItem.button?.highlight(true)
        }

        // Clicks in other apps, the desktop or other menu bar items close the panel (a global monitor
        // needs no permission for mouse events). Clicks on this item go through `toggleDashboard`.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeDashboard() }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeDashboard() }
        }
    }

    /// Keeps the panel's top edge just below the menu bar, centred under the item and inside the
    /// screen, whatever height the dashboard currently needs.
    private func resizePanel(to size: CGSize) {
        guard isDashboardOpen, size.width > 0, size.height > 0,
              let button = statusItem.button, let barWindow = button.window else { return }
        let item = barWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = barWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? item
        let margin: CGFloat = 8
        let x = min(max(item.midX - size.width / 2, screen.minX + margin), screen.maxX - size.width - margin)
        let top = min(barWindow.frame.minY, screen.maxY) - 5
        let frame = NSRect(x: x.rounded(), y: (top - size.height).rounded(),
                           width: ceil(size.width), height: ceil(size.height))
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        // The shadow follows the drawn rounded shape, which only exists after the content draws.
        DispatchQueue.main.async { [weak self] in self?.panel.invalidateShadow() }
    }

    /// Fades the panel out, then releases the dashboard.
    private func closeDashboard() {
        guard isDashboardOpen, !isFadingOut else { return }
        stopObservingOutside()
        statusItem.button?.highlight(false)
        monitor.setDashboardVisible(false)
        isFadingOut = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.finishFadeOut() }
        }
    }

    private func finishFadeOut() {
        guard isFadingOut else { return }
        isFadingOut = false
        panel.orderOut(nil)
        panel.contentView = nil
        hostingView = nil
        panel.alphaValue = 1
    }

    private func stopObservingOutside() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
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

        /// Starts a metric group: a gap after the previous one, then the group's icon.
        func startGroup(_ symbol: String) {
            if title.length > 0 { title.append(text(Self.groupGap, .normal)) }
            title.append(icon(symbol))
        }

        func append(_ value: String, severity: Severity, description: String) {
            title.append(text(" ", .normal))
            title.append(text(value, severity))
            descriptions.append(description)
        }

        if visibility.cpu {
            startGroup("cpu")
            let percent = summary.cpuPercent
            append("\(Self.padded(percent))%",
                   severity: percent.map { Severity.cpu(percent: $0) } ?? .normal,
                   description: "CPU usage \(percent.map { "\($0)%" } ?? "–")")
        }
        if visibility.memory {
            startGroup("memorychip")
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
        // All visible temperatures share one thermometer; the tooltip names each of them.
        if temperatures.contains(where: \.0) { startGroup("thermometer.medium") }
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

    /// An SF Symbol sized and centred on the title's cap height. Template symbols in a text attachment
    /// are tinted with the run's text colour, so they dim on inactive displays exactly like the text.
    private func icon(_ name: String) -> NSAttributedString {
        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .medium)
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return NSAttributedString() }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: ((font.capHeight - image.size.height) / 2).rounded(),
                                   width: image.size.width, height: image.size.height)
        let icon = NSMutableAttributedString(attachment: attachment)
        icon.addAttribute(.font, value: font, range: NSRange(location: 0, length: icon.length))
        return icon
    }

    /// Space between metric groups (an en space plus a regular one).
    private static let groupGap = "\u{2002} "

    /// Pads to two digits with a figure space (same width as a digit) so values keep their
    /// position as they move between 9 and 10.
    private static func padded(_ value: Int?) -> String {
        guard let value else { return figureSpace + "–" }
        return value < 10 ? figureSpace + "\(value)" : "\(value)"
    }
}

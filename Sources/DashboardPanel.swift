import AppKit
import SwiftUI

/// Borderless floating panel for the dashboard. Replaces `NSPopover`, whose Liquid Glass chrome
/// draws its own light frame and corner radius; here the SwiftUI content draws the whole shape
/// (widget-style gradient, rim and corners) and the window only adds the system shadow.
///
/// Non-activating, like Spotlight: it takes keyboard focus (Esc, ⌘Q) without activating the app,
/// so the frontmost app keeps its menu bar.
final class DashboardPanel: NSPanel {
    /// Esc pressed.
    var onCancel: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // The dashboard is designed dark-only; native controls inside follow this appearance.
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Hosting view that reports every change of the SwiftUI content's ideal size, so the panel can
/// resize to it while keeping its top edge under the menu bar.
final class DashboardHostingView<Content: View>: NSHostingView<Content> {
    var onSizeChange: ((CGSize) -> Void)?

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        // Read after the current update so SwiftUI has laid out the new content.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.onSizeChange?(self.intrinsicContentSize)
        }
    }
}

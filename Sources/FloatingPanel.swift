import AppKit
import SwiftUI

@MainActor
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect, contentView hostView: NSView) {
        super.init(contentRect: contentRect,
                   styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView, .hudWindow],
                   backing: .buffered, defer: false)
        self.isFloatingPanel = true
        self.level = .floating
        self.isMovableByWindowBackground = true
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.becomesKeyOnlyIfNeeded = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false
        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true

        // Translucent vibrancy container — .hudWindow material
        let visual = NSVisualEffectView(frame: contentRect)
        visual.material = .hudWindow
        visual.blendingMode = .behindWindow
        visual.state = .active
        visual.wantsLayer = true
        visual.layer?.cornerRadius = 14
        visual.layer?.masksToBounds = true
        visual.layer?.borderWidth = 1
        visual.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        visual.autoresizingMask = [.width, .height]

        // Soft drop shadow via the window (hasShadow) plus a subtle layer shadow for depth
        visual.layer?.shadowColor = NSColor.black.withAlphaComponent(0.22).cgColor
        visual.layer?.shadowOpacity = 0.32
        visual.layer?.shadowRadius = 18
        visual.layer?.shadowOffset = NSSize(width: 0, height: -8)
        // masksToBounds must stay true for cornerRadius, so shadow is provided by the window's hasShadow;
        // the layer shadow above is kept subtle and will clip — window shadow is the visible soft drop.

        // Embed the SwiftUI hosting view inside the vibrancy view
        hostView.frame = visual.bounds
        hostView.autoresizingMask = [.width, .height]
        hostView.wantsLayer = true
        hostView.layer?.cornerRadius = 14
        hostView.layer?.masksToBounds = true
        visual.addSubview(hostView)
        self.contentView = visual

        // Ensure the window itself is rounded
        self.contentView?.wantsLayer = true
        self.contentView?.layer?.cornerRadius = 14
        self.contentView?.layer?.masksToBounds = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
        NotificationCenter.default.post(name: .floatingPanelDidCancel, object: nil)
    }
}

extension Notification.Name {
    static let floatingPanelDidCancel = Notification.Name("floatingPanelDidCancel")
    static let floatingPanelWantsClose = Notification.Name("floatingPanelWantsClose")
}

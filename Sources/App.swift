import SwiftUI
import AppKit
import Carbon
import ApplicationServices
import ServiceManagement

// MARK: - Entry

@main
struct MyClipboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Settings { EmptyView() }
    }
}

// MARK: - AppDelegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var store: ClipboardStore!
    private var hotKeyManager: HotKeyManager!
    private var floatingPanel: FloatingPanel?
    private var previousApp: NSRunningApplication?
    private var floatingHostingView: NSView?
    private var menuBarViewModel: MenuBarViewModel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = ClipboardStore.shared
        menuBarViewModel = MenuBarViewModel()
        setupStatusItem()
        setupPopover()
        setupHotKey()
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let img = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "MyClipboard") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "📋"
            }
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        store.isAccessibilityGranted = AXIsProcessTrusted()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func setupPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let hosting = NSHostingController(rootView: MenuBarView(
            store: store,
            viewModel: menuBarViewModel,
            onSelect: { [weak self] item in self?.handleSelectFromPopover(item) },
            onClosePopover: { [weak self] in self?.popover.performClose(nil) }
        ))
        hosting.view.frame.size = NSSize(width: 380, height: 520)
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: 380, height: 520)
    }

    func popoverDidClose(_ notification: Notification) {}

    // MARK: Hotkey

    private func setupHotKey() {
        hotKeyManager = HotKeyManager()
        hotKeyManager.register { [weak self] in
            Task { @MainActor in self?.toggleFloatingPanel() }
        }
    }

    // MARK: Floating panel (Spotlight)

    private func toggleFloatingPanel() {
        if let panel = floatingPanel, panel.isVisible {
            hideFloatingPanel()
        } else {
            showFloatingPanel()
        }
    }

    private func showFloatingPanel() {
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        } else if previousApp == nil {
            previousApp = NSWorkspace.shared.runningApplications.first { $0.isActive && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
        }
        store.isAccessibilityGranted = AXIsProcessTrusted()

        let spotlightVM = SpotlightViewModel()
        let content = SpotlightView(
            store: store,
            viewModel: spotlightVM,
            onPaste: { [weak self] item in self?.handlePasteFromSpotlight(item) },
            onClose: { [weak self] in self?.hideFloatingPanel() }
        )
        let hosting = NSHostingView(rootView: content)
        hosting.frame = NSRect(x: 0, y: 0, width: 560, height: 480)
        floatingHostingView = hosting

        let targetScreen: NSScreen? = {
            let mouse = NSEvent.mouseLocation
            for s in NSScreen.screens where NSMouseInRect(mouse, s.frame, false) { return s }
            return NSScreen.main ?? NSScreen.screens.first
        }()
        let screenFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelW: CGFloat = 560
        let panelH: CGFloat = 470
        let origin = NSPoint(x: screenFrame.midX - panelW/2, y: screenFrame.midY - panelH/2 + 80)

        if floatingPanel == nil {
            floatingPanel = FloatingPanel(contentRect: NSRect(x: origin.x, y: origin.y, width: panelW, height: panelH), contentView: hosting)
            floatingPanel?.center()
            floatingPanel?.setFrameOrigin(origin)
        } else {
            floatingPanel?.contentView = hosting
            floatingPanel?.setFrameOrigin(origin)
            floatingPanel?.setContentSize(NSSize(width: panelW, height: panelH))
        }

        floatingPanel?.orderFrontRegardless()
        floatingPanel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in self.floatingPanel?.makeFirstResponder(hosting) }
        NotificationCenter.default.addObserver(self, selector: #selector(handleFloatingCancel), name: .floatingPanelDidCancel, object: nil)
    }

    @objc private func handleFloatingCancel() { hideFloatingPanel() }

    private func hideFloatingPanel() {
        floatingPanel?.orderOut(nil)
        if let prev = previousApp {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 50_000_000)
                prev.activate(options: [.activateIgnoringOtherApps])
            }
        }
    }

    // MARK: Paste handlers

    private func handleSelectFromPopover(_ item: ClipboardItem) {
        popover.performClose(nil)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 180_000_000)
            self.doPaste(item)
        }
    }

    private func handlePasteFromSpotlight(_ item: ClipboardItem) {
        hideFloatingPanel()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            self.doPaste(item)
        }
    }

    private func doPaste(_ item: ClipboardItem) {
        let trusted = AXIsProcessTrusted()
        store.isAccessibilityGranted = trusted
        store.paste(item)
        if !trusted {
            NSSound.beep()
        } else if let prev = previousApp {
            prev.activate(options: [.activateIgnoringOtherApps])
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager.unregister()
        store.save()
    }
}

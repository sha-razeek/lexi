import AppKit
import SwiftUI

/// Floating glass panel that accepts keyboard input cleanly when summoned via shortcut or menu bar.
final class FloatingGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class LookupPopupController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private var panel: FloatingGlassPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?

    private let panelWidth: CGFloat = 420
    private let panelHeight: CGFloat = 490
    private let compactHeight: CGFloat = 390

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    var isVisible: Bool {
        panel?.isVisible == true
    }

    /// Triggered by global shortcut: toggles open (and focuses search input) or closes if already open & unpinned.
    func toggleQuickLookup() {
        if isVisible && !appState.isPopupPinned {
            hide()
            return
        }
        show(near: nil)
    }

    func show(near anchorPoint: CGPoint? = nil) {
        let panel = ensurePanel()
        let desiredHeight: CGFloat = appState.compactMode ? compactHeight : panelHeight
        let targetFrame = computePopupFrame(anchor: anchorPoint, size: CGSize(width: panelWidth, height: desiredHeight))

        let wasVisible = panel.isVisible
        if !wasVisible {
            panel.alphaValue = 0
            panel.setFrame(targetFrame.offsetBy(dx: 0, dy: 8), display: true)
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        focusEditableTextField(in: panel)

        if !wasVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.17
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1.0
                panel.animator().setFrame(targetFrame, display: true)
            }
        }

        // Re-assert first responder on next run-loop tick and after animation settles (handles cold app launches)
        for delay in [0.0, 0.08] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak panel] in
                guard let self, let panel, panel.isVisible else { return }
                NSApp.activate(ignoringOtherApps: true)
                panel.makeKeyAndOrderFront(nil)
                self.focusEditableTextField(in: panel)
            }
        }

        installDismissMonitors()
    }

    private func focusEditableTextField(in window: NSWindow) {
        guard let contentView = window.contentView,
              let textField = Self.findEditableTextField(in: contentView) else { return }
        window.makeFirstResponder(textField)
        textField.currentEditor()?.selectAll(nil)
    }

    static func findEditableTextField(in view: NSView) -> NSTextField? {
        if let tf = view as? NSTextField, tf.isEditable {
            return tf
        }
        for subview in view.subviews {
            if let found = findEditableTextField(in: subview) {
                return found
            }
        }
        return nil
    }

    func hide() {
        removeDismissMonitors()
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.11
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
            }
        })
    }

    private func ensurePanel() -> FloatingGlassPanel {
        if let existing = panel {
            return existing
        }

        let rect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        let panel = FloatingGlassPanel(
            contentRect: rect,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self

        let rootSwiftUIView = LookupPopupView(
            appState: appState,
            onClose: { [weak self] in self?.hide() }
        )
        let hostingView = NSHostingView(rootView: rootSwiftUIView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false

        let container: NSView
        if #available(macOS 26.0, *) {
            let glassView = NSGlassEffectView(frame: rect)
            glassView.style = .regular
            glassView.cornerRadius = 22
            glassView.contentView = hostingView
            container = glassView
        } else {
            let effectView = NSVisualEffectView(frame: rect)
            effectView.material = .hudWindow
            effectView.blendingMode = .behindWindow
            effectView.state = .active
            effectView.wantsLayer = true
            effectView.layer?.cornerRadius = 22
            effectView.layer?.masksToBounds = true
            effectView.addSubview(hostingView)
            NSLayoutConstraint.activate([
                hostingView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
                hostingView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
                hostingView.topAnchor.constraint(equalTo: effectView.topAnchor),
                hostingView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor)
            ])
            container = effectView
        }

        panel.contentView = container
        self.panel = panel
        return panel
    }

    /// Positions the popup either Spotlight-style in the upper-center of the active display or near the cursor,
    /// always strictly inside `visibleFrame` (never overlapping the menu bar or off-screen).
    private func computePopupFrame(anchor: CGPoint?, size: CGSize) -> NSRect {
        let mousePt = anchor ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mousePt) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 870)
        let margin: CGFloat = 14

        if anchor == nil && appState.popupPositionMode == .screenCenter {
            let x = visible.midX - size.width / 2
            // Spotlight-style upper-middle placement
            let preferredTop = visible.maxY - min(140, visible.height * 0.16)
            var y = preferredTop - size.height
            y = max(visible.minY + margin, min(y, visible.maxY - size.height - margin))
            return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
        }

        let cursorOffset: CGFloat = 16
        var x = mousePt.x - size.width * 0.35
        x = max(visible.minX + margin, min(x, visible.maxX - size.width - margin))

        var y = mousePt.y - size.height - cursorOffset
        if y < visible.minY + margin {
            y = mousePt.y + cursorOffset
        }
        y = max(visible.minY + margin, min(y, visible.maxY - size.height - margin))

        return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }

    // MARK: - Window Delegate

    func windowDidMove(_ notification: Notification) {
        if panel?.isVisible == true && NSApp.currentEvent?.type == .leftMouseDragged {
            appState.isPopupPinned = true
        }
    }

    // MARK: - Dismissal Monitors

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.appState.isPopupPinned else { return }
                self.hide()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.keyCode == 53 { // Escape
                self.appState.isPopupPinned = false
                self.hide()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}

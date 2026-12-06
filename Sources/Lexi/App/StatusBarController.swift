import AppKit
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private let appState: AppState
    private let popupController: LookupPopupController
    private var statusItem: NSStatusItem
    private var menuPanel: FloatingGlassPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var settingsWindow: NSWindow?

    private let panelSize = CGSize(width: 332, height: 436)

    init(appState: AppState, popupController: LookupPopupController) {
        self.appState = appState
        self.popupController = popupController
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureStatusItem()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        let image = NSImage(
            systemSymbolName: "bookmark.fill",
            accessibilityDescription: "Lexi Dictionary"
        )
        image?.isTemplate = true
        button.image = image
        button.toolTip = "Lexi Dictionary (\(appState.hotkeyCombo.displayString))"
        button.action = #selector(handleStatusItemClick(_:))
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func ensureMenuPanel() -> FloatingGlassPanel {
        if let existing = menuPanel {
            return existing
        }

        let rect = NSRect(origin: .zero, size: panelSize)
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

        let rootView = MenuBarPopoverView(
            appState: appState,
            onOpenSettings: { [weak self] in
                self?.hideMenuPanel()
                self?.openSettingsWindow()
            },
            onLookupInPopup: { [weak self] word, langCode in
                guard let self else { return }
                let anchor = self.menuPanelAnchorPoint()
                self.hideMenuPanel()
                self.appState.performLookup(
                    word: word,
                    preferredLanguageCode: langCode,
                    showPopup: true,
                    anchorPoint: anchor
                )
            }
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false

        let container: NSView
        if #available(macOS 26.0, *) {
            let glassView = NSGlassEffectView(frame: rect)
            glassView.style = .regular
            glassView.cornerRadius = 18
            glassView.contentView = hostingView
            container = glassView
        } else {
            let effectView = NSVisualEffectView(frame: rect)
            effectView.material = .popover
            effectView.blendingMode = .behindWindow
            effectView.state = .active
            effectView.wantsLayer = true
            effectView.layer?.cornerRadius = 18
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
        self.menuPanel = panel
        return panel
    }

    @objc private func handleStatusItemClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            toggleMenuPanel()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            hideMenuPanel()
            showContextMenu()
        } else {
            toggleMenuPanel()
        }
    }

    func toggleMenuPanel() {
        if let panel = menuPanel, panel.isVisible {
            hideMenuPanel()
        } else {
            showMenuPanel()
        }
    }

    private func showMenuPanel() {
        let panel = ensureMenuPanel()
        let targetFrame = computeMenuPanelFrame()

        panel.alphaValue = 0
        panel.setFrame(targetFrame.offsetBy(dx: 0, dy: 6), display: true)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if let contentView = panel.contentView,
           let tf = LookupPopupController.findEditableTextField(in: contentView) {
            panel.makeFirstResponder(tf)
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
            panel.animator().setFrame(targetFrame, display: true)
        }

        DispatchQueue.main.async { [weak panel] in
            guard let panel, panel.isVisible else { return }
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
            if let contentView = panel.contentView,
               let tf = LookupPopupController.findEditableTextField(in: contentView) {
                panel.makeFirstResponder(tf)
            }
        }

        installDismissMonitors()
    }

    func hideMenuPanel() {
        removeDismissMonitors()
        guard let panel = menuPanel, panel.isVisible else { return }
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

    /// Computes a frame strictly inside `screen.visibleFrame` (always below the menu bar and notch).
    private func computeMenuPanelFrame() -> NSRect {
        let buttonScreenRect: NSRect
        if let button = statusItem.button, let win = button.window {
            buttonScreenRect = win.convertToScreen(button.convert(button.bounds, to: nil))
        } else {
            let mouse = NSEvent.mouseLocation
            buttonScreenRect = NSRect(x: mouse.x - 12, y: mouse.y - 24, width: 24, height: 24)
        }

        let centerPt = CGPoint(x: buttonScreenRect.midX, y: buttonScreenRect.midY)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(centerPt) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 870)

        let margin: CGFloat = 10
        let topGap: CGFloat = 8

        var x = buttonScreenRect.midX - panelSize.width / 2
        x = max(visible.minX + margin, min(x, visible.maxX - panelSize.width - margin))

        // Strictly below both the status item AND `visible.maxY` (safe below notch/menu bar)
        let topAnchor = min(buttonScreenRect.minY, visible.maxY) - topGap
        var y = topAnchor - panelSize.height
        y = max(visible.minY + margin, min(y, visible.maxY - panelSize.height - topGap))

        return NSRect(x: round(x), y: round(y), width: panelSize.width, height: panelSize.height)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let clickPt = NSEvent.mouseLocation
                if let btn = self.statusItem.button, let win = btn.window {
                    let btnRect = win.convertToScreen(btn.convert(btn.bounds, to: nil))
                    if btnRect.insetBy(dx: -4, dy: -4).contains(clickPt) {
                        return
                    }
                }
                self.hideMenuPanel()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.menuPanel?.isVisible == true else { return event }
            if event.keyCode == 53 { // Escape
                self.hideMenuPanel()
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

    private func showContextMenu() {
        let menu = NSMenu()
        let lookupItem = NSMenuItem(
            title: "Quick Lookup (\(appState.hotkeyCombo.displayString))",
            action: #selector(triggerQuickLookup),
            keyEquivalent: ""
        )
        lookupItem.target = self
        menu.addItem(lookupItem)

        let settingsItem = NSMenuItem(
            title: "Languages & Settings…",
            action: #selector(openSettingsFromMenu),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Lexi",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func triggerQuickLookup() {
        appState.handleGlobalHotkeyTriggered()
    }

    @objc private func openSettingsFromMenu() {
        openSettingsWindow()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func openSettingsWindow() {
        if let window = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Lexi Settings"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.center()
        window.contentViewController = NSHostingController(rootView: SettingsView(appState: appState))

        self.settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func menuPanelAnchorPoint() -> CGPoint {
        if let frame = menuPanel?.frame {
            return CGPoint(x: frame.midX, y: frame.maxY)
        }
        if let button = statusItem.button, let win = button.window {
            let rect = win.convertToScreen(button.convert(button.bounds, to: nil))
            return CGPoint(x: rect.midX, y: rect.minY)
        }
        return NSEvent.mouseLocation
    }
}

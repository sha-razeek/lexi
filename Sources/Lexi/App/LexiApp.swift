import AppKit
import Foundation

@main
@MainActor
final class LexiAppMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // Menu bar only (no Dock icon)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState!
    private var popupController: LookupPopupController!
    private var statusBarController: StatusBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let state = AppState()
        let popup = LookupPopupController(appState: state)
        let statusBar = StatusBarController(appState: state, popupController: popup)

        state.onToggleQuickLookup = { [weak popup] in
            popup?.toggleQuickLookup()
        }
        state.onShowPopupAtPoint = { [weak popup] point in
            popup?.show(near: point)
        }
        state.onHidePopup = { [weak popup] in
            popup?.hide()
        }
        state.onOpenSettings = { [weak statusBar] in
            statusBar?.openSettingsWindow()
        }

        self.appState = state
        self.popupController = popup
        self.statusBarController = statusBar

        // If running with --lookup <word>, look up that word immediately;
        // otherwise open the Quick Lookup popup ready to type right away!
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--lookup"), idx + 1 < args.count {
            let word = args[idx + 1]
            state.performLookup(word: word, showPopup: true)
        } else {
            DispatchQueue.main.async {
                state.searchFocusTrigger &+= 1
                popup.show(near: nil)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        appState.searchFocusTrigger &+= 1
        popupController.show(near: nil)
        return true
    }
}

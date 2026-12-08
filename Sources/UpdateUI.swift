import AppKit

/// Single place that turns a manual update-check result into UI (was copy-pasted in 2 places).
enum UpdateUI {
    static func present(_ result: UpdateResult, updateWindow: UpdateWindowController?) {
        switch result {
        case .available(let info):
            updateWindow?.showUpdate(info)
        case .upToDate:
            alert("You're up to date", "latch is already running the latest version.", .informational)
        case .failed(let why):
            alert("Update check failed", why.message, .warning)
        }
    }

    private static func alert(_ title: String, _ text: String, _ style: NSAlert.Style) {
        let a = NSAlert()
        a.messageText     = title
        a.informativeText = text
        a.alertStyle      = style
        a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

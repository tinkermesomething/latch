import AppKit

/// A shell action (script or command) that latch will execute with the user's full permissions.
struct ExecutableChange: Equatable {
    let moduleName: String
    let slot:       String        // "On connect" / "On disconnect"
    let kind:       ActionKind
    let text:       String        // script path or command line
}

/// Confirmation gate for actions that run arbitrary code. Used when a user saves an automation
/// and when a config file (possibly from someone else) is imported.
enum ActionApproval {

    /// The executable text of an action, or nil if it doesn't run code.
    static func executableText(_ a: UserModuleAction) -> String? {
        switch a.kind {
        case .runScript:  return a.scriptPath.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        case .runCommand: return a.command.flatMap    { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        default:          return nil
        }
    }

    /// Executable actions in `new` that are not identical (same module, same slot, same kind+text) in `old`.
    static func changes(from old: [UserModuleConfig], to new: [UserModuleConfig]) -> [ExecutableChange] {
        var out = [ExecutableChange]()
        for module in new {
            let previous = old.first { $0.id == module.id }
            for (slot, action, before) in [
                ("On connect",    module.onConnect,    previous?.onConnect),
                ("On disconnect", module.onDisconnect, previous?.onDisconnect),
            ] {
                guard let text = executableText(action) else { continue }
                if let before, before.kind == action.kind, executableText(before) == text { continue }
                out.append(ExecutableChange(moduleName: module.name, slot: slot, kind: action.kind, text: text))
            }
        }
        return out
    }

    /// Modal confirmation. Returns true only if the user explicitly allows. Cancel is the default button.
    static func confirm(_ changes: [ExecutableChange], context: String) -> Bool {
        guard !changes.isEmpty else { return true }
        let shown = changes.prefix(5).map { c -> String in
            let text = c.text.count > 200 ? String(c.text.prefix(200)) + "…" : c.text
            return "• \(c.moduleName) — \(c.slot) (\(c.kind == .runScript ? "script" : "command")):\n   \(text)"
        }
        let more = changes.count > 5 ? "\n…and \(changes.count - 5) more." : ""

        let alert = NSAlert()
        alert.alertStyle      = .critical
        alert.messageText     = "Allow latch to run \(changes.count == 1 ? "this" : "these \(changes.count)") on your Mac?"
        alert.informativeText = "\(context)\n\nlatch runs these with your full user permissions every time the device connects or disconnects. Only allow code you wrote or trust.\n\n"
                              + shown.joined(separator: "\n") + more
        alert.addButton(withTitle: "Cancel")   // first button = default (Return)
        alert.addButton(withTitle: "Allow")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }
}

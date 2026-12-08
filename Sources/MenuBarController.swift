import AppKit

final class MenuBarController: NSObject {

    private var statusItem: NSStatusItem!
    private let configManager:            ConfigManager
    private let moduleRegistry:           ModuleRegistry
    private let settingsWindowController: SettingsWindowController
    private let aboutWindowController:    AboutWindowController
    private let updateWindowController:   UpdateWindowController
    private let updateChecker:            UpdateChecker
    private let menu = NSMenu()
    private var appearanceObservation: NSKeyValueObservation?
    private var lastIcon: (state: IconState, dark: Bool)?

    init(
        configManager:            ConfigManager,
        moduleRegistry:           ModuleRegistry,
        settingsWindowController: SettingsWindowController,
        aboutWindowController:    AboutWindowController,
        updateWindowController:   UpdateWindowController,
        updateChecker:            UpdateChecker
    ) {
        self.configManager            = configManager
        self.moduleRegistry           = moduleRegistry
        self.settingsWindowController = settingsWindowController
        self.aboutWindowController    = aboutWindowController
        self.updateWindowController   = updateWindowController
        self.updateChecker            = updateChecker
        super.init()
    }

    // MARK: - Setup

    func start(wiringConfigWatcher: Bool = true) {
        statusItem      = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate   = self
        statusItem.menu = menu
        updateIcon()
        // Badge states are pre-rendered per appearance — re-render when light/dark flips.
        appearanceObservation = statusItem.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateIcon() }
        }

        // Registry status changes (automation status update or module list change)
        moduleRegistry.onChanged = { [weak self] in
            DispatchQueue.main.async { self?.updateIcon() }
        }

        if wiringConfigWatcher { startConfigWatcher() }
    }

    /// Wire the FSEvents-driven config reload. Called separately on first run so that
    /// config writes during the welcome wizard don't trigger startAll() prematurely.
    func startConfigWatcher() {
        // Config file changed on disk — delegate to registry which handles reload + rebuild
        configManager.onChanged = { [weak self] in
            guard let self else { return }
            self.moduleRegistry.reloadFromConfig()
            self.updateIcon()
        }
    }

    // MARK: - Icon

    private func aggregateState() -> IconState {
        let statuses = moduleRegistry.active.map { $0.status }
        func any(_ match: (AutomationStatus) -> Bool) -> Bool { statuses.contains(where: match) }
        if any({ if case .error    = $0 { return true }; return false }) { return .error    }
        if any({ if case .degraded = $0 { return true }; return false }) { return .degraded }
        if any({ if case .disabled = $0 { return true }; return false }) { return .disabled }
        return .ok
    }

    func updateIcon() {
        guard let button = statusItem.button else { return }
        let state = aggregateState()
        let dark  = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        // Only touch the button when something changed — avoids a redraw feedback loop with the observer.
        if lastIcon?.state == state && lastIcon?.dark == dark { return }
        lastIcon = (state, dark)
        button.image   = MenuBarIcon.image(state: state, dark: dark)
        button.toolTip = "latch — \(state.summary)"
    }
}

// MARK: - NSMenuDelegate

extension MenuBarController: NSMenuDelegate {

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()

        for automation in moduleRegistry.active {
            // Section header (bold, non-clickable)
            let header = NSMenuItem(title: automation.displayName, action: nil, keyEquivalent: "")
            header.isEnabled = false
            header.attributedTitle = NSAttributedString(
                string: automation.displayName,
                attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)]
            )
            menu.addItem(header)

            // Enable / Disable toggle
            let toggle = ClosureMenuItem(title: "Enabled") { [weak self, weak automation] in
                guard let self, let automation else { return }
                let newEnabled = !automation.isEnabled
                if newEnabled { automation.start() } else { automation.stop() }
                self.configManager.setEnabled(automationId: automation.id, enabled: newEnabled)
                self.updateIcon()
            }
            toggle.state = automation.isEnabled ? .on : .off
            menu.addItem(toggle)

            // Status line
            let statusLine = NSMenuItem(title: automation.status.displayString, action: nil, keyEquivalent: "")
            statusLine.isEnabled = false
            menu.addItem(statusLine)

            // Automation-specific extras (e.g. Launch/Quit DisplayLink, layout info)
            for item in automation.extraMenuItems { menu.addItem(item) }

            menu.addItem(.separator())
        }

        let aboutItem = ClosureMenuItem(title: "About latch") { [weak self] in
            self?.aboutWindowController.showWindow()
        }
        menu.addItem(aboutItem)

        let checkUpdatesItem = ClosureMenuItem(title: "Check for Updates...") { [weak self] in
            guard let self else { return }
            self.updateChecker.checkManual(skippedVersions: self.configManager.config.skippedVersions) { [weak self] result in
                UpdateUI.present(result, updateWindow: self?.updateWindowController)
            }
        }
        menu.addItem(checkUpdatesItem)

        menu.addItem(.separator())

        let logsItem = ClosureMenuItem(title: "Open Logs") { [weak self] in self?.configManager.openLogs() }
        menu.addItem(logsItem)

        let settingsItem = ClosureMenuItem(title: "Settings") { [weak self] in
            self?.settingsWindowController.showWindow()
        }
        settingsItem.keyEquivalent = ","
        menu.addItem(settingsItem)

        let loginEnabled = LaunchAtLogin.isEnabled()
        let loginItem = ClosureMenuItem(title: "Launch at Login") {
            LaunchAtLogin.setEnabled(!loginEnabled)
        }
        loginItem.state = loginEnabled ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }
}

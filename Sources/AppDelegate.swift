import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var configManager:            ConfigManager!
    private var moduleRegistry:           ModuleRegistry!
    private var menuBarController:        MenuBarController!
    private var settingsWindowController: SettingsWindowController!
    private var aboutWindowController:    AboutWindowController!
    private var updateWindowController:   UpdateWindowController!
    private var updateChecker:            UpdateChecker!
    private var welcomeWindowController:  WelcomeWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        configManager  = ConfigManager()
        moduleRegistry = ModuleRegistry(configManager: configManager)

        // Detect first run before any writes happen (config file won't exist yet)
        let isFirstRun = !FileManager.default.fileExists(atPath: CONFIG_URL.path)

        settingsWindowController = SettingsWindowController(configManager: configManager, moduleRegistry: moduleRegistry)
        aboutWindowController    = AboutWindowController()
        updateWindowController   = UpdateWindowController(configManager: configManager)
        updateChecker            = UpdateChecker()

        menuBarController = MenuBarController(
            configManager:            configManager,
            moduleRegistry:           moduleRegistry,
            settingsWindowController: settingsWindowController,
            aboutWindowController:    aboutWindowController,
            updateWindowController:   updateWindowController,
            updateChecker:            updateChecker
        )

        // Wire "Check for Updates" button in Settings > General
        settingsWindowController.onCheckForUpdates = { [weak self] in
            guard let self else { return }
            self.updateChecker.checkManual(skippedVersions: self.configManager.config.skippedVersions) { [weak self] result in
                UpdateUI.present(result, updateWindow: self?.updateWindowController)
            }
        }

        if isFirstRun {
            // Don't wire configManager.onChanged yet — any config write during the wizard
            // (e.g. module toggles, keyboard layout saves) fires FSEvents → reloadFromConfig()
            // → automation.reloadConfig() → start() → IOHIDManager → Input Monitoring prompt
            // mid-wizard. Defer the watcher until the wizard completes.
            menuBarController.start(wiringConfigWatcher: false)
            welcomeWindowController = WelcomeWindowController(configManager: configManager, moduleRegistry: moduleRegistry)
            welcomeWindowController.onCompleted = { [weak self] in
                guard let self else { return }
                self.menuBarController.startConfigWatcher()
                // Request notification permission before starting modules — calling
                // this from within IOHIDManager callbacks is too late, macOS won't prompt.
                NotificationManager.requestAuthorizationIfNeeded()
                self.moduleRegistry.startAll()
            }
            welcomeWindowController.show()
        } else {
            menuBarController.start()
            // Request notification permission upfront in the proper app launch context.
            NotificationManager.requestAuthorizationIfNeeded()
            moduleRegistry.startAll()
        }

        // Non-blocking update check — fires after a short delay so launch is not held up
        updateChecker.onUpdateAvailable = { [weak self] info in
            self?.updateWindowController.showUpdate(info)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.updateChecker.checkAsync(skippedVersions: self.configManager.config.skippedVersions)
        }

        log("latch started")
    }
}

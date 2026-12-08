import AppKit

final class UpdateWindowController: NSWindowController {

    private var releaseInfo: ReleaseInfo!
    private let configManager: ConfigManager

    init(configManager: ConfigManager) {
        self.configManager = configManager
        super.init(window: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Public

    func showUpdate(_ info: ReleaseInfo) {
        releaseInfo = info
        if window == nil { buildWindow() }
        updateContent()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.center()
    }

    // MARK: - Build

    private var titleLabel:     NSTextField!
    private var notesView:      NSScrollView!
    private var notesText:      NSTextView!
    private var skipButton:     NSButton!
    private var downloadButton: NSButton!
    private var spinner:        NSProgressIndicator!

    private func buildWindow() {
        let w = NSWindow(
            contentRect: .zero,
            styleMask:   [.titled, .closable],
            backing:     .buffered,
            defer:       false
        )
        w.title = "Update Available"
        w.isReleasedWhenClosed = false

        let content = w.contentView!
        content.translatesAutoresizingMaskIntoConstraints = false

        // Title label
        titleLabel = NSTextField(labelWithString: "")
        titleLabel.font = .boldSystemFont(ofSize: 16)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(titleLabel)

        // Subtitle
        let subtitle = NSTextField(labelWithString: "Release notes:")
        subtitle.textColor = .secondaryLabelColor
        subtitle.font = .systemFont(ofSize: 12)
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(subtitle)

        // Scrollable notes
        notesText = NSTextView()
        notesText.isEditable      = false
        notesText.isSelectable    = true
        notesText.backgroundColor = .textBackgroundColor
        notesText.font            = .monospacedSystemFont(ofSize: 12, weight: .regular)
        notesText.textContainerInset = NSSize(width: 8, height: 8)
        notesText.autoresizingMask = [.width]

        notesView = NSScrollView()
        notesView.documentView         = notesText
        notesView.hasVerticalScroller  = true
        notesView.hasHorizontalScroller = false
        notesView.autohidesScrollers   = true
        notesView.borderType           = .bezelBorder
        notesView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(notesView)

        // Skip button
        skipButton = NSButton(title: "Skip This Version", target: self, action: #selector(skipTapped))
        skipButton.bezelStyle = .rounded
        skipButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(skipButton)

        // Download & Install button (primary)
        downloadButton = NSButton(title: "Download & Install", target: self, action: #selector(downloadTapped))
        downloadButton.bezelStyle    = .rounded
        downloadButton.keyEquivalent = "\r"
        downloadButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(downloadButton)

        // Spinner — shown while downloading
        spinner = NSProgressIndicator()
        spinner.style              = .spinning
        spinner.controlSize        = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(spinner)

        // Dismiss button
        let dismissButton = NSButton(title: "Later", target: self, action: #selector(dismissTapped))
        dismissButton.bezelStyle = .rounded
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(dismissButton)

        NSLayoutConstraint.activate([
            // Title
            titleLabel.topAnchor.constraint(equalTo: content.topAnchor,       constant: 24),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),

            // Subtitle
            subtitle.topAnchor.constraint(equalTo: titleLabel.bottomAnchor,    constant: 16),
            subtitle.leadingAnchor.constraint(equalTo: content.leadingAnchor,  constant: 24),

            // Notes scroll view
            notesView.topAnchor.constraint(equalTo: subtitle.bottomAnchor,     constant: 6),
            notesView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            notesView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            notesView.heightAnchor.constraint(equalToConstant: 180),

            // Buttons row — right-aligned
            downloadButton.topAnchor.constraint(equalTo: notesView.bottomAnchor, constant: 20),
            downloadButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            downloadButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),

            spinner.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            spinner.trailingAnchor.constraint(equalTo: downloadButton.leadingAnchor, constant: -8),

            dismissButton.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            dismissButton.trailingAnchor.constraint(equalTo: spinner.leadingAnchor, constant: -8),

            skipButton.centerYAnchor.constraint(equalTo: downloadButton.centerYAnchor),
            skipButton.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),

            // Minimum window width
            content.widthAnchor.constraint(greaterThanOrEqualToConstant: 440),
        ])

        self.window = w
        content.layoutSubtreeIfNeeded()
        w.setContentSize(content.fittingSize)
    }

    private func updateContent() {
        titleLabel.stringValue = "latch \(releaseInfo.version) is available"
        let notes = releaseInfo.releaseNotes.isEmpty ? "(No release notes provided.)" : releaseInfo.releaseNotes
        notesText.string = notes
    }

    // MARK: - Actions

    @objc private func downloadTapped() {
        // No trusted pkg + signature in the release → never auto-install; send the user to the release page.
        guard let pkgURL = releaseInfo.pkgURL, let sigURL = releaseInfo.sigURL else {
            log("UpdateChecker: release has no trusted signed pkg — opening release page")
            NSWorkspace.shared.open(releaseInfo.htmlURL)
            window?.close()
            return
        }

        downloadButton.isEnabled = false
        downloadButton.title     = "Downloading…"
        spinner.startAnimation(nil)

        let version = releaseInfo.version
        let htmlURL = releaseInfo.htmlURL

        // Fetch both off the main thread; verify before anything touches disk or Installer.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = UpdateInstaller.fetchAndVerify(pkgURL: pkgURL, sigURL: sigURL, version: version)
            DispatchQueue.main.async {
                guard let self else { return }
                self.spinner.stopAnimation(nil)
                switch outcome {
                case .success(let pkgPath):
                    // Hand off to macOS installer — user sees the standard install flow
                    NSWorkspace.shared.open(pkgPath)
                    self.window?.close()
                case .failure(let reason):
                    log("UpdateChecker: update rejected — \(reason)")
                    self.downloadButton.isEnabled = true
                    self.downloadButton.title     = "Download & Install"
                    let alert = NSAlert()
                    alert.alertStyle      = .critical
                    alert.messageText     = "Update not installed"
                    alert.informativeText = "\(reason)\n\nlatch only installs updates signed by its release key. You can download the release manually from GitHub."
                    alert.addButton(withTitle: "OK")
                    alert.addButton(withTitle: "Open Release Page")
                    if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(htmlURL) }
                }
            }
        }
    }

    @objc private func skipTapped() {
        configManager.skipVersion(releaseInfo.version)
        window?.close()
    }

    @objc private func dismissTapped() {
        window?.close()
    }
}

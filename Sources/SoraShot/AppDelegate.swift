import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private weak var pinClipMenuItem: NSMenuItem?
    private weak var togglePinsMenuItem: NSMenuItem?
    private weak var closePinsMenuItem: NSMenuItem?
    private var langObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        setupHotkeys()
        langObserver = NotificationCenter.default.addObserver(
            forName: .soraShotLanguageChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.setupMainMenu()
                self?.rebuildMenu()
            }
        }
        if !ScreenCaptureEngine.hasScreenRecordingPermission() {
            SettingsWindow.show { [weak self] in
                self?.rebuildMenu()
            }
        }
        Task {
            await UpdateChecker.checkForUpdates(manual: false)
        }
    }

    /// Starts a new SoraShot instance once this process exits (required by macOS after granting Screen Recording).
    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        let bundlePath = Bundle.main.bundlePath
        let pid = String(ProcessInfo.processInfo.processIdentifier)
        if bundlePath.hasSuffix(".app") {
            p.arguments = [
                "-c",
                "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                bundlePath,
                pid
            ]
        } else {
            let exePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
            p.arguments = [
                "-c",
                "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; \"$0\" >/dev/null 2>&1 &",
                exePath,
                pid
            ]
        }
        try? p.run()
        NSApp.terminate(nil)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: L10n.settingsMenu, action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.quit, action: #selector(quitApp), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.editMenu)
        editMenu.addItem(withTitle: L10n.undo, action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: L10n.redo, action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.selectAll, action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: L10n.windowMenu)
        windowMenu.addItem(withTitle: L10n.closePin, action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = ImageHelpers.makeMenuBarIcon()
            button.toolTip = "SoraShot"
        }
        statusItem = item
        rebuildMenu()
    }

    private func setupHotkeys() {
        let mgr = HotkeyManager.shared
        mgr.onAction = { [weak self] action in
            self?.handleHotkey(action)
        }
        mgr.reregisterAll()
    }

    private func handleHotkey(_ action: HotkeyAction) {
        switch action {
        case .captureArea, .captureAreaF1:
            startCapture()
        case .ocrArea:
            startOCR()
        case .longScreenshot:
            startLongScreenshot()
        case .pinClipboard:
            pinClipboard()
        case .quickCapture:
            QuickCapture.captureDisplayUnderMouse()
        case .togglePins:
            PinWindowManager.shared.toggleHideAll()
        }
    }

    private func makeMenuTitle(_ label: String, shortcut: String, hasConflict: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: 290)]
        let titleAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuFont(ofSize: 0),
            .paragraphStyle: style
        ]
        let hintText = hasConflict ? "\(shortcut) ⚠️" : shortcut
        let hintColor: NSColor = hasConflict ? .systemOrange : .secondaryLabelColor
        let hintAttr: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuFont(ofSize: 0),
            .foregroundColor: hintColor,
            .paragraphStyle: style
        ]
        let result = NSMutableAttributedString(string: "\(label)\t", attributes: titleAttr)
        result.append(NSAttributedString(string: hintText, attributes: hintAttr))
        return result
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        let hk = HotkeyManager.shared

        var captureShortcut = hk.binding(for: .captureArea).displayString
        if hk.useF1Shortcut {
            captureShortcut += " / \(hk.binding(for: .captureAreaF1).displayString)"
        }
        let captureConflict = hk.isRegistrationFailed(for: .captureArea) || (hk.useF1Shortcut && hk.isRegistrationFailed(for: .captureAreaF1))
        let captureItem = NSMenuItem(title: L10n.captureArea, action: #selector(startCapture), keyEquivalent: "")
        captureItem.attributedTitle = makeMenuTitle(L10n.captureArea, shortcut: captureShortcut, hasConflict: captureConflict)
        captureItem.target = self
        menu.addItem(captureItem)

        let quickItem = NSMenuItem(title: L10n.quickCapture, action: #selector(startQuickCapture), keyEquivalent: "")
        quickItem.attributedTitle = makeMenuTitle(L10n.quickCapture, shortcut: hk.binding(for: .quickCapture).displayString, hasConflict: hk.isRegistrationFailed(for: .quickCapture))
        quickItem.target = self
        menu.addItem(quickItem)

        let ocrItem = NSMenuItem(title: L10n.ocrArea, action: #selector(startOCR), keyEquivalent: "")
        ocrItem.attributedTitle = makeMenuTitle(L10n.ocrArea, shortcut: hk.binding(for: .ocrArea).displayString, hasConflict: hk.isRegistrationFailed(for: .ocrArea))
        ocrItem.target = self
        menu.addItem(ocrItem)

        let longItem = NSMenuItem(title: L10n.longScreenshot, action: #selector(startLongScreenshot), keyEquivalent: "")
        longItem.attributedTitle = makeMenuTitle(L10n.longScreenshot, shortcut: hk.binding(for: .longScreenshot).displayString, hasConflict: hk.isRegistrationFailed(for: .longScreenshot))
        longItem.target = self
        menu.addItem(longItem)

        let pinClipItem = NSMenuItem(title: L10n.pinClipboard, action: #selector(pinClipboard), keyEquivalent: "")
        pinClipItem.attributedTitle = makeMenuTitle(L10n.pinClipboard, shortcut: hk.binding(for: .pinClipboard).displayString, hasConflict: hk.isRegistrationFailed(for: .pinClipboard))
        pinClipItem.target = self
        pinClipMenuItem = pinClipItem
        menu.addItem(pinClipItem)

        menu.addItem(.separator())

        let togglePinsItem = NSMenuItem(
            title: L10n.hideShowPins,
            action: #selector(toggleAllPins),
            keyEquivalent: ""
        )
        togglePinsItem.attributedTitle = makeMenuTitle(L10n.hideShowPins, shortcut: hk.binding(for: .togglePins).displayString, hasConflict: hk.isRegistrationFailed(for: .togglePins))
        togglePinsItem.target = self
        togglePinsMenuItem = togglePinsItem
        menu.addItem(togglePinsItem)

        let closePinsItem = NSMenuItem(
            title: L10n.closeAllPins,
            action: #selector(closeAllPins),
            keyEquivalent: ""
        )
        closePinsItem.target = self
        closePinsMenuItem = closePinsItem
        menu.addItem(closePinsItem)

        let f1Item = NSMenuItem(
            title: L10n.f1ShortcutToggle,
            action: #selector(toggleF1),
            keyEquivalent: ""
        )
        f1Item.target = self
        f1Item.state = HotkeyManager.shared.useF1Shortcut ? .on : .off
        menu.addItem(f1Item)

        // Language submenu
        let langMenu = NSMenu()
        for lang in AppLanguage.allCases {
            let item = NSMenuItem(title: lang.displayName, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            item.state = (AppLanguage.current == lang) ? .on : .off
            langMenu.addItem(item)
        }
        let langParent = NSMenuItem(title: L10n.languageMenu, action: nil, keyEquivalent: "")
        langParent.submenu = langMenu
        menu.addItem(langParent)

        let settingsItem = NSMenuItem(title: L10n.settingsMenu, action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let updateItem = NSMenuItem(title: L10n.checkForUpdates, action: #selector(checkForUpdates), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let infoItem = NSMenuItem(title: L10n.launchAtLoginHint, action: nil, keyEquivalent: "")
        infoItem.isEnabled = false
        menu.addItem(infoItem)

        let quitItem = NSMenuItem(title: L10n.quit, action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    @objc private func startCapture() {
        CaptureSessionManager.shared.start(mode: .standard)
    }

    @objc private func startQuickCapture() {
        QuickCapture.captureDisplayUnderMouse()
    }

    @objc private func startOCR() {
        CaptureSessionManager.shared.start(mode: .ocrOnly)
    }

    @objc private func startLongScreenshot() {
        CaptureSessionManager.shared.start(mode: .longScroll)
    }

    func menuWillOpen(_ menu: NSMenu) {
        let hasImage = ImageHelpers.imageFromClipboard() != nil
        let hasText = !(NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        pinClipMenuItem?.isEnabled = hasImage || hasText
        togglePinsMenuItem?.isEnabled = PinWindowManager.shared.pinCount > 0
        closePinsMenuItem?.isEnabled = PinWindowManager.shared.pinCount > 0
    }

    @objc private func pinClipboard() {
        if let img = ImageHelpers.imageFromClipboard() {
            PinWindowManager.shared.pin(cgImage: img)
        } else if let text = NSPasteboard.general.string(forType: .string),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            PinWindowManager.shared.pin(text: text)
        } else {
            NSSound.beep()
        }
    }

    @objc private func toggleAllPins() {
        PinWindowManager.shared.toggleHideAll()
    }

    @objc private func closeAllPins() {
        PinWindowManager.shared.closeAll()
    }

    @objc private func toggleF1() {
        HotkeyManager.shared.useF1Shortcut.toggle()
        rebuildMenu()
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let lang = AppLanguage(rawValue: raw) {
            AppLanguage.current = lang
        }
    }

    @objc private func openSettings() {
        SettingsWindow.show { [weak self] in
            self?.rebuildMenu()
        }
    }

    @objc private func checkForUpdates() {
        Task {
            await UpdateChecker.checkForUpdates(manual: true)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

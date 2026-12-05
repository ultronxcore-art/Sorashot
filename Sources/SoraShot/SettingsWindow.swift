import AppKit
import ApplicationServices
import ServiceManagement

@MainActor
final class SettingsWindow: NSWindow {
    private static var activeWindow: SettingsWindow?
    private let onSettingsChanged: () -> Void

    static func show(onSettingsChanged: @escaping () -> Void) {
        if let existing = activeWindow {
            existing.refreshAll()
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = SettingsWindow(onSettingsChanged: onSettingsChanged)
        activeWindow = win
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private let screenStatusLabel = NSTextField(labelWithString: "")
    private let axStatusLabel = NSTextField(labelWithString: "")
    private let permRelaunchLabel = NSTextField(labelWithString: "")
    private let shortcutFeedbackLabel = NSTextField(labelWithString: "")
    private var recorderButtons: [HotkeyAction: ShortcutRecorderButton] = [:]
    private var f1Check: NSButton?
    private var loginCheck: NSButton?
    private var langPopup: NSPopUpButton?
    private var formatPopup: NSPopUpButton?
    private var stylePopup: NSPopUpButton?
    private var activeObserver: NSObjectProtocol?
    private var langObserver: NSObjectProtocol?
    private var permPollTimer: Timer?
    private var dragHelperPanel: DragToAuthorizePanel?
    private var initialScreenGranted = ScreenCaptureEngine.hasScreenRecordingPermission()
    private var relaunchTriggered = false
    private var relaunchWorkItem: DispatchWorkItem?

    private init(onSettingsChanged: @escaping () -> Void) {
        self.onSettingsChanged = onSettingsChanged
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 655),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        title = L10n.settingsTitle
        isReleasedWhenClosed = false
        setupUI()
        refreshPermissions()
        startPermissionPolling()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPermissions()
                if let loginCheck = self?.loginCheck {
                    self?.updateLoginCheckbox(loginCheck)
                }
            }
        }
        langObserver = NotificationCenter.default.addObserver(
            forName: .soraShotLanguageChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.title = L10n.settingsTitle
                self.setupUI()
                self.refreshPermissions()
            }
        }
    }

    override func close() {
        permPollTimer?.invalidate()
        permPollTimer = nil
        relaunchWorkItem?.cancel()
        relaunchWorkItem = nil
        dragHelperPanel?.close()
        dragHelperPanel = nil
        if let observer = activeObserver {
            NotificationCenter.default.removeObserver(observer)
            activeObserver = nil
        }
        if let observer = langObserver {
            NotificationCenter.default.removeObserver(observer)
            langObserver = nil
        }
        for (_, btn) in recorderButtons {
            btn.cancelIfRecording()
        }
        super.close()
        SettingsWindow.activeWindow = nil
    }

    private func setupUI() {
        recorderButtons.removeAll()
        let root = NSView(frame: contentView?.bounds ?? .zero)
        root.autoresizingMask = [.width, .height]
        contentView = root

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Language row
        let langLabel = NSTextField(labelWithString: "\(L10n.languageMenu):")
        langLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        let langPop = NSPopUpButton()
        for lang in AppLanguage.allCases {
            langPop.addItem(withTitle: lang.displayName)
            langPop.lastItem?.representedObject = lang.rawValue
            if lang == AppLanguage.current {
                langPop.select(langPop.lastItem)
            }
        }
        langPop.target = self
        langPop.action = #selector(languageChanged(_:))
        langPopup = langPop

        let langRow = NSStackView(views: [langLabel, langPop])
        langRow.orientation = .horizontal
        langRow.spacing = 10
        stack.addArrangedSubview(langRow)

        // Default save format row
        let formatLabel = NSTextField(labelWithString: "\(L10n.defaultFormatLabel):")
        formatLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        let formatPop = NSPopUpButton()
        for format in CaptureImageFormat.allCases {
            formatPop.addItem(withTitle: "\(format.displayName) (.\(format.fileExtension))")
            formatPop.lastItem?.representedObject = format.rawValue
            if format == CaptureImageFormat.default {
                formatPop.select(formatPop.lastItem)
            }
        }
        formatPop.target = self
        formatPop.action = #selector(defaultFormatChanged(_:))
        formatPopup = formatPop

        let formatRow = NSStackView(views: [formatLabel, formatPop])
        formatRow.orientation = .horizontal
        formatRow.spacing = 10
        stack.addArrangedSubview(formatRow)

        // Capture style row
        let styleLabel = NSTextField(labelWithString: "\(L10n.captureStyleLabel):")
        styleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        let stylePop = NSPopUpButton()
        for style in CaptureCursorStyle.allCases {
            stylePop.addItem(withTitle: style.displayName)
            stylePop.lastItem?.representedObject = style.rawValue
            if style == CaptureCursorStyle.default {
                stylePop.select(stylePop.lastItem)
            }
        }
        stylePop.target = self
        stylePop.action = #selector(captureStyleChanged(_:))
        stylePopup = stylePop

        let styleRow = NSStackView(views: [styleLabel, stylePop])
        styleRow.orientation = .horizontal
        styleRow.spacing = 10
        stack.addArrangedSubview(styleRow)

        // F1 Toggle
        let f1 = NSButton(checkboxWithTitle: L10n.f1ShortcutToggle, target: self, action: #selector(f1Toggled(_:)))
        f1.state = HotkeyManager.shared.useF1Shortcut ? .on : .off
        f1Check = f1
        stack.addArrangedSubview(f1)

        // Launch at Login Toggle
        let login = NSButton(checkboxWithTitle: L10n.launchAtLogin, target: self, action: #selector(launchAtLoginToggled(_:)))
        updateLoginCheckbox(login)
        loginCheck = login
        stack.addArrangedSubview(login)

        // Shortcuts section
        let scHeader = NSTextField(labelWithString: L10n.shortcutsSection)
        scHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        stack.addArrangedSubview(scHeader)

        let shortcutRows: [(HotkeyAction, String)] = [
            (.captureArea, L10n.captureArea),
            (.quickCapture, L10n.quickCapture),
            (.ocrArea, L10n.ocrArea),
            (.longScreenshot, L10n.longScreenshot),
            (.pinClipboard, L10n.pinClipboard),
            (.togglePins, L10n.hideShowPins)
        ]

        for (action, title) in shortcutRows {
            let row = makeShortcutRow(title: title, action: action)
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }

        shortcutFeedbackLabel.font = .systemFont(ofSize: 11.5)
        shortcutFeedbackLabel.textColor = .systemOrange
        shortcutFeedbackLabel.isHidden = true
        stack.addArrangedSubview(shortcutFeedbackLabel)
        refreshShortcutConflicts()

        let resetBtn = NSButton(title: L10n.resetDefaults, target: self, action: #selector(resetShortcuts))
        resetBtn.bezelStyle = .rounded
        stack.addArrangedSubview(resetBtn)

        // Permissions section
        let permHeader = NSTextField(labelWithString: L10n.permissionsSection)
        permHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        stack.addArrangedSubview(permHeader)

        let screenRow = makePermissionRow(
            title: L10n.screenRecordingPerm,
            statusLabel: screenStatusLabel,
            action: #selector(openScreenRecording)
        )
        stack.addArrangedSubview(screenRow)
        screenRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let axRow = makePermissionRow(
            title: L10n.accessibilityPerm,
            statusLabel: axStatusLabel,
            action: #selector(openAccessibility)
        )
        stack.addArrangedSubview(axRow)
        axRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        permRelaunchLabel.font = .systemFont(ofSize: 11.5, weight: .medium)
        permRelaunchLabel.textColor = .systemGreen
        permRelaunchLabel.isHidden = true
        stack.addArrangedSubview(permRelaunchLabel)

        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -18)
        ])
    }

    private func makeShortcutRow(title: String, action: HotkeyAction) -> NSStackView {
        let nameLbl = NSTextField(labelWithString: title)
        nameLbl.font = .systemFont(ofSize: 12.5)
        nameLbl.lineBreakMode = .byTruncatingTail
        nameLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let recorder = ShortcutRecorderButton(
            binding: HotkeyManager.shared.binding(for: action),
            onRecorded: { [weak self] newBinding in
                guard let self else { return true }
                if HotkeyManager.shared.conflictingAction(for: newBinding, excluding: action) != nil {
                    NSSound.beep()
                    self.shortcutFeedbackLabel.stringValue = L10n.duplicateShortcutHint
                    self.shortcutFeedbackLabel.isHidden = false
                    return false
                }
                HotkeyManager.shared.setBinding(newBinding, for: action)
                self.refreshShortcutConflicts()
                self.onSettingsChanged()
                return true
            },
            onModifierRequired: { [weak self] in
                NSSound.beep()
                self?.shortcutFeedbackLabel.stringValue = L10n.modifierRequiredHint
                self?.shortcutFeedbackLabel.isHidden = false
            }
        )
        recorderButtons[action] = recorder

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [nameLbl, spacer, recorder])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    private func makePermissionRow(title: String, statusLabel: NSTextField, action: Selector) -> NSStackView {
        let nameLbl = NSTextField(labelWithString: title)
        nameLbl.font = .systemFont(ofSize: 12.5)
        nameLbl.lineBreakMode = .byTruncatingTail
        nameLbl.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.font = .systemFont(ofSize: 11.5, weight: .semibold)
        statusLabel.setContentHuggingPriority(.required, for: .horizontal)
        let btn = NSButton(title: L10n.openPrivacyPane, target: self, action: action)
        btn.bezelStyle = .rounded

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [nameLbl, spacer, statusLabel, btn])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    private func refreshShortcutConflicts() {
        let failed = HotkeyManager.shared.failedActions
        if failed.isEmpty {
            shortcutFeedbackLabel.stringValue = ""
            shortcutFeedbackLabel.isHidden = true
        } else {
            shortcutFeedbackLabel.stringValue = "⚠️ \(L10n.hotkeyConflictWarning)"
            shortcutFeedbackLabel.isHidden = false
        }
        for (action, btn) in recorderButtons {
            btn.contentTintColor = HotkeyManager.shared.isRegistrationFailed(for: action) ? .systemOrange : nil
        }
        let f1Failed = HotkeyManager.shared.useF1Shortcut && HotkeyManager.shared.isRegistrationFailed(for: .captureAreaF1)
        f1Check?.contentTintColor = f1Failed ? .systemOrange : nil
    }

    private func updateLoginCheckbox(_ checkbox: NSButton) {
        let status = SMAppService.mainApp.status
        checkbox.state = (status == .enabled || status == .requiresApproval) ? .on : .off
        checkbox.title = status == .requiresApproval
            ? "\(L10n.launchAtLogin) (\(L10n.launchAtLoginApprovalHint))"
            : L10n.launchAtLogin
    }

    func refreshAll() {
        if let langPopup {
            for item in langPopup.itemArray where (item.representedObject as? String) == AppLanguage.current.rawValue {
                langPopup.select(item)
                break
            }
        }
        if let formatPopup {
            for item in formatPopup.itemArray where (item.representedObject as? String) == CaptureImageFormat.default.rawValue {
                formatPopup.select(item)
                break
            }
        }
        if let stylePopup {
            for item in stylePopup.itemArray where (item.representedObject as? String) == CaptureCursorStyle.default.rawValue {
                stylePopup.select(item)
                break
            }
        }
        f1Check?.state = HotkeyManager.shared.useF1Shortcut ? .on : .off
        if let loginCheck {
            updateLoginCheckbox(loginCheck)
        }
        for (action, btn) in recorderButtons {
            btn.updateBinding(HotkeyManager.shared.binding(for: action))
        }
        refreshShortcutConflicts()
        refreshPermissions()
    }

    private func startPermissionPolling() {
        permPollTimer?.invalidate()
        permPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPermissions()
            }
        }
    }

    func refreshPermissions() {
        let hasScreen = ScreenCaptureEngine.hasScreenRecordingPermission()
        screenStatusLabel.stringValue = hasScreen ? L10n.grantedStatus : L10n.notGrantedStatus
        screenStatusLabel.textColor = hasScreen ? .systemGreen : .systemOrange

        let hasAX = AXIsProcessTrusted()
        axStatusLabel.stringValue = hasAX ? L10n.grantedStatus : L10n.notGrantedStatus
        axStatusLabel.textColor = hasAX ? .systemGreen : .secondaryLabelColor

        if hasScreen && hasAX {
            dragHelperPanel?.close()
            dragHelperPanel = nil
        }

        if !initialScreenGranted && hasScreen && !relaunchTriggered {
            relaunchTriggered = true
            dragHelperPanel?.close()
            dragHelperPanel = nil
            permRelaunchLabel.stringValue = L10n.relaunchToApply
            permRelaunchLabel.isHidden = false
            let item = DispatchWorkItem {
                AppDelegate.relaunch()
            }
            relaunchWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
        }
    }

    @objc private func languageChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let lang = AppLanguage(rawValue: raw) {
            AppLanguage.current = lang
        }
    }

    @objc private func defaultFormatChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let format = CaptureImageFormat(rawValue: raw) {
            CaptureImageFormat.default = format
            onSettingsChanged()
        }
    }

    @objc private func captureStyleChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
           let style = CaptureCursorStyle(rawValue: raw) {
            CaptureCursorStyle.default = style
            onSettingsChanged()
        }
    }

    @objc private func f1Toggled(_ sender: NSButton) {
        HotkeyManager.shared.useF1Shortcut = (sender.state == .on)
        refreshShortcutConflicts()
        onSettingsChanged()
    }

    @objc private func launchAtLoginToggled(_ sender: NSButton) {
        do {
            if sender.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSSound.beep()
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.launchAtLoginErrorTitle
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        updateLoginCheckbox(sender)
        onSettingsChanged()
    }

    @objc private func resetShortcuts() {
        HotkeyManager.shared.resetDefaults()
        f1Check?.state = HotkeyManager.shared.useF1Shortcut ? .on : .off
        for (action, btn) in recorderButtons {
            btn.updateBinding(HotkeyManager.shared.binding(for: action))
        }
        refreshShortcutConflicts()
        onSettingsChanged()
    }

    @objc private func openScreenRecording() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        if !ScreenCaptureEngine.hasScreenRecordingPermission() {
            showDragHelperPanel()
        }
    }

    @objc private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        if !AXIsProcessTrusted() {
            showDragHelperPanel()
        }
    }

    private func showDragHelperPanel() {
        if dragHelperPanel == nil {
            dragHelperPanel = DragToAuthorizePanel()
        }
        dragHelperPanel?.orderFront(nil)
    }
}

@MainActor
private final class DragToAuthorizePanel: NSPanel {
    init() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let size = NSSize(width: 240, height: 112)
        let rect = NSRect(x: screen.maxX - size.width - 28, y: screen.midY - size.height / 2, width: size.width, height: size.height)
        super.init(
            contentRect: rect,
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        title = "SoraShot"
        level = .floating
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let dragView = AppDragSourceView(frame: NSRect(origin: .zero, size: size))
        dragView.autoresizingMask = [.width, .height]
        contentView = dragView
    }
}

private final class AppDragSourceView: NSView, NSDraggingSource {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let iconView = NSImageView(frame: NSRect(x: 16, y: 34, width: 44, height: 44))
        iconView.image = NSApp.applicationIconImage
        addSubview(iconView)

        let label = NSTextField(wrappingLabelWithString: L10n.dragToAllowHint)
        label.font = .systemFont(ofSize: 11.5)
        label.textColor = .labelColor
        label.frame = NSRect(x: 70, y: 20, width: 156, height: 72)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    override func mouseDragged(with event: NSEvent) {
        let bundleURL = Bundle.main.bundleURL as NSURL
        let item = NSDraggingItem(pasteboardWriter: bundleURL)
        let icon = NSApp.applicationIconImage ?? NSImage(size: NSSize(width: 44, height: 44))
        let pt = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: pt.x - 22, y: pt.y - 22, width: 44, height: 44), contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }
}

@MainActor
private final class ShortcutRecorderButton: NSButton {
    private static weak var activeRecorder: ShortcutRecorderButton?

    private var binding: ShortcutBinding
    private var isRecording = false
    private let onRecorded: (ShortcutBinding) -> Bool
    private let onModifierRequired: () -> Void
    private var localMonitor: Any?
    private var resignObserver: NSObjectProtocol?

    init(
        binding: ShortcutBinding,
        onRecorded: @escaping (ShortcutBinding) -> Bool,
        onModifierRequired: @escaping () -> Void
    ) {
        self.binding = binding
        self.onRecorded = onRecorded
        self.onModifierRequired = onModifierRequired
        super.init(frame: .zero)
        bezelStyle = .rounded
        font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        title = binding.displayString
        target = self
        action = #selector(startRecording)
        widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func updateBinding(_ newBinding: ShortcutBinding) {
        binding = newBinding
        isRecording = false
        stopMonitor()
        title = binding.displayString
    }

    @objc private func startRecording() {
        if isRecording {
            stopRecording()
            return
        }
        if let previous = ShortcutRecorderButton.activeRecorder, previous !== self {
            previous.cancelIfRecording()
        }
        ShortcutRecorderButton.activeRecorder = self
        isRecording = true
        title = L10n.pressShortcut
        HotkeyManager.shared.unregisterAll()

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else { return event }
            if event.keyCode == 53 { // Esc cancels
                self.stopRecording()
                return nil
            }
            let mods = ShortcutBinding.carbonModifiers(from: event.modifierFlags)
            let isFunctionKey = ShortcutBinding.isFunctionKey(UInt32(event.keyCode))
            if mods == 0 && !isFunctionKey {
                self.onModifierRequired()
                return nil
            }
            let newBinding = ShortcutBinding(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            if self.onRecorded(newBinding) {
                self.binding = newBinding
            }
            self.stopRecording()
            return nil
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.cancelIfRecording()
            }
        }
    }

    private func stopRecording() {
        isRecording = false
        if ShortcutRecorderButton.activeRecorder === self {
            ShortcutRecorderButton.activeRecorder = nil
        }
        stopMonitor()
        title = binding.displayString
        HotkeyManager.shared.reregisterAll()
    }

    func cancelIfRecording() {
        if isRecording {
            stopRecording()
        }
    }

    private func stopMonitor() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        if let observer = resignObserver {
            NotificationCenter.default.removeObserver(observer)
            resignObserver = nil
        }
    }
}

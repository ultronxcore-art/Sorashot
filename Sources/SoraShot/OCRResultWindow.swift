import AppKit

@MainActor
final class OCRResultWindow: NSWindow {
    private static var activeWindow: OCRResultWindow?

    private let result: OCRResult
    private let textView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var langObserver: NSObjectProtocol?

    static func show(result: OCRResult) {
        activeWindow?.close()
        let win = OCRResultWindow(result: result)
        activeWindow = win
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(result: OCRResult) {
        self.result = result
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        title = L10n.ocrResultTitle
        isReleasedWhenClosed = false
        level = .floating
        minSize = NSSize(width: 360, height: 220)
        setupUI()
        langObserver = NotificationCenter.default.addObserver(
            forName: .soraShotLanguageChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let savedText = self.textView.string
                self.title = L10n.ocrResultTitle
                self.setupUI()
                if !savedText.isEmpty {
                    self.textView.string = savedText
                }
            }
        }
    }

    override func close() {
        if let observer = langObserver {
            NotificationCenter.default.removeObserver(observer)
            langObserver = nil
        }
        super.close()
        OCRResultWindow.activeWindow = nil
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            close()
        } else {
            super.keyDown(with: event)
        }
    }

    private func setupUI() {
        let root = NSView(frame: contentView?.bounds ?? .zero)
        root.autoresizingMask = [.width, .height]
        contentView = root

        // Top bar
        let topBar = NSStackView()
        topBar.orientation = .horizontal
        topBar.spacing = 8
        topBar.translatesAutoresizingMaskIntoConstraints = false

        if result.hasTable {
            let badge = NSTextField(labelWithString: "  \(L10n.tableDetectedBadge)  ")
            badge.font = .systemFont(ofSize: 11, weight: .semibold)
            badge.textColor = .systemBlue
            badge.wantsLayer = true
            badge.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.14).cgColor
            badge.layer?.cornerRadius = 6
            topBar.addArrangedSubview(badge)
        }

        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .secondaryLabelColor
        topBar.addArrangedSubview(NSView())
        topBar.addArrangedSubview(statusLabel)

        // Scrollable text view
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let isEmpty = result.plainText.isEmpty && !result.hasTable
        textView.isEditable = !isEmpty
        textView.isSelectable = !isEmpty
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.font = result.hasTable
            ? .monospacedSystemFont(ofSize: 12.5, weight: .regular)
            : .systemFont(ofSize: 13)
        textView.string = isEmpty ? "" : (result.markdownTable ?? result.plainText)
        textView.autoresizingMask = [.width]
        scroll.documentView = textView

        if isEmpty {
            let emptyLabel = NSTextField(labelWithString: L10n.noTextFound)
            emptyLabel.font = .systemFont(ofSize: 13)
            emptyLabel.textColor = .secondaryLabelColor
            emptyLabel.alignment = .center
            emptyLabel.translatesAutoresizingMaskIntoConstraints = false
            scroll.addSubview(emptyLabel)
            NSLayoutConstraint.activate([
                emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
                emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
                emptyLabel.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.leadingAnchor, constant: 16),
                emptyLabel.trailingAnchor.constraint(lessThanOrEqualTo: scroll.trailingAnchor, constant: -16)
            ])
        }

        // Bottom buttons
        let buttons = NSStackView()
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let copyPlainBtn = NSButton(title: L10n.copyText, target: self, action: #selector(copyPlain))
        copyPlainBtn.bezelStyle = .rounded
        copyPlainBtn.isEnabled = !isEmpty
        buttons.addArrangedSubview(copyPlainBtn)

        if result.hasTable {
            let copyMdBtn = NSButton(title: L10n.copyMarkdownTable, target: self, action: #selector(copyMarkdown))
            copyMdBtn.bezelStyle = .rounded
            buttons.addArrangedSubview(copyMdBtn)

            let copyTsvBtn = NSButton(title: L10n.copyTSV, target: self, action: #selector(copyTSV))
            copyTsvBtn.bezelStyle = .rounded
            copyTsvBtn.keyEquivalent = "\r"
            buttons.addArrangedSubview(copyTsvBtn)
        } else {
            copyPlainBtn.keyEquivalent = "\r"
        }

        root.addSubview(topBar)
        root.addSubview(scroll)
        root.addSubview(buttons)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),

            scroll.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12),

            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])
    }

    @objc private func copyPlain() {
        let text = result.hasTable ? result.plainText : textView.string
        guard !text.isEmpty else { return }
        copyString(text)
    }

    @objc private func copyMarkdown() {
        let text = textView.string.isEmpty ? (result.markdownTable ?? "") : textView.string
        guard !text.isEmpty else { return }
        copyString(text)
    }

    @objc private func copyTSV() {
        let text = result.tsvTable ?? textView.string
        guard !text.isEmpty else { return }
        copyString(text)
    }

    private func copyString(_ str: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(str, forType: .string)
        statusLabel.stringValue = L10n.copiedToast
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.statusLabel.stringValue = ""
        }
    }
}

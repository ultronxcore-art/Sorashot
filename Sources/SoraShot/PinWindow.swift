import AppKit
import CoreGraphics

@MainActor
final class PinWindowManager {
    static let shared = PinWindowManager()
    private var windows: [PinWindow] = []
    private(set) var arePinsHidden = false

    var pinCount: Int { windows.count }

    func pin(cgImage: CGImage, initialScreenRect: CGRect? = nil) {
        if arePinsHidden {
            toggleHideAll()
        }
        let cascadeOffset = CGFloat(windows.count % 8) * 24.0
        let win = PinWindow(cgImage: cgImage, initialScreenRect: initialScreenRect, cascadeOffset: cascadeOffset)
        win.onClose = { [weak self, weak win] in
            guard let self, let win else { return }
            self.windows.removeAll { $0 === win }
        }
        windows.append(win)
        win.makeKeyAndOrderFront(nil)
    }

    func pin(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let img = renderTextCard(trimmed) else { return }
        pin(cgImage: img)
    }

    func toggleHideAll() {
        guard !windows.isEmpty else { return }
        arePinsHidden.toggle()
        for w in windows {
            if arePinsHidden {
                w.orderOut(nil)
            } else {
                w.orderFront(nil)
            }
        }
    }

    func closeAll() {
        let copy = windows
        windows.removeAll()
        arePinsHidden = false
        for w in copy {
            w.close()
        }
    }

    private func renderTextCard(_ text: String) -> CGImage? {
        let font = NSFont.systemFont(ofSize: 15, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor
        ]
        let maxW: CGFloat = 480
        let padding: CGFloat = 16
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let bounding = attrStr.boundingRect(
            with: NSSize(width: maxW - padding * 2, height: 800),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let cardW = ceil(max(120, min(maxW, bounding.width + padding * 2)))
        let cardH = ceil(max(44, min(800, bounding.height + padding * 2)))
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        let scale: CGFloat = targetScreen?.backingScaleFactor ?? 2.0
        let pxW = Int(cardW * scale)
        let pxH = Int(cardH * scale)

        return ImageHelpers.renderBitmap(width: pxW, height: pxH) { cg in
            cg.scaleBy(x: scale, y: scale)

            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: cardW, height: cardH), xRadius: 8, yRadius: 8).fill()

            // Flip context for AppKit multi-line text drawing so top/bottom lines align cleanly
            if let current = NSGraphicsContext.current {
                NSGraphicsContext.current = NSGraphicsContext(cgContext: current.cgContext, flipped: true)
            }
            cg.saveGState()
            cg.translateBy(x: 0, y: cardH)
            cg.scaleBy(x: 1, y: -1)
            attrStr.draw(
                with: NSRect(x: padding, y: padding, width: cardW - padding * 2, height: cardH - padding * 2),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            cg.restoreGState()
        }
    }
}

private final class PinWindow: NSPanel {
    private(set) var cgImage: CGImage
    var onClose: (() -> Void)?

    private let basePointSize: CGSize
    private var zoomScale: CGFloat = 1.0
    private let imageView: NSImageView
    private let closeButton: NSButton
    private let zoomBadge: NSTextField
    private var zoomHideWorkItem: DispatchWorkItem?
    private var hoverArea: NSTrackingArea?

    init(cgImage: CGImage, initialScreenRect: CGRect?, cascadeOffset: CGFloat = 0) {
        self.cgImage = cgImage

        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        let scale = targetScreen?.backingScaleFactor ?? 2.0
        let defaultWidth = max(40, CGFloat(cgImage.width) / scale)
        let defaultHeight = max(40, CGFloat(cgImage.height) / scale)

        let frame: CGRect
        if let rect = initialScreenRect, rect.width > 10, rect.height > 10 {
            self.basePointSize = rect.size
            frame = rect
        } else {
            let screenFrame = targetScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
            let clampedW = min(defaultWidth, screenFrame.width * 0.8)
            let clampedH = min(defaultHeight, screenFrame.height * 0.8)
            self.basePointSize = CGSize(width: clampedW, height: clampedH)
            frame = CGRect(
                x: screenFrame.midX - clampedW / 2 + cascadeOffset,
                y: screenFrame.midY - clampedH / 2 - cascadeOffset,
                width: clampedW,
                height: clampedH
            )
        }

        self.imageView = NSImageView(frame: CGRect(origin: .zero, size: frame.size))
        self.imageView.image = NSImage(cgImage: cgImage, size: frame.size)
        self.imageView.imageScaling = .scaleProportionallyUpOrDown
        self.imageView.autoresizingMask = [.width, .height]
        self.imageView.wantsLayer = true
        self.imageView.layer?.borderColor = NSColor.systemGray.withAlphaComponent(0.6).cgColor
        self.imageView.layer?.borderWidth = 1.5

        let btn = NSButton(frame: NSRect(x: 6, y: frame.height - 26, width: 20, height: 20))
        btn.bezelStyle = .circular
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        btn.layer?.cornerRadius = 10
        btn.attributedTitle = NSAttributedString(
            string: "✕",
            attributes: [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 11, weight: .bold)
            ]
        )
        btn.autoresizingMask = [.maxXMargin, .minYMargin]
        btn.isHidden = true
        self.closeButton = btn

        let badge = NSTextField(labelWithString: "100%")
        badge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        badge.textColor = .white
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        badge.layer?.cornerRadius = 6
        badge.frame = NSRect(x: (frame.width - 48) / 2, y: 8, width: 48, height: 20)
        badge.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
        badge.isHidden = true
        self.zoomBadge = badge

        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false

        btn.target = self
        btn.action = #selector(closePin)

        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.autoresizingMask = [.width, .height]
        container.addSubview(imageView)
        container.addSubview(btn)
        container.addSubview(badge)
        contentView = container

        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        container.addTrackingArea(area)
        hoverArea = area
    }

    override var canBecomeKey: Bool { true }

    override func mouseEntered(with event: NSEvent) {
        closeButton.isHidden = false
    }

    override func mouseExited(with event: NSEvent) {
        closeButton.isHidden = true
    }

    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers?.lowercased()
        if event.keyCode == 53 { // Esc
            closePin()
        } else if event.modifierFlags.contains(.command), key == "c" {
            ImageHelpers.copyToClipboard(cgImage)
        } else if event.modifierFlags.contains(.command), key == "s" {
            ImageHelpers.saveWithPanel(cgImage)
        } else if event.modifierFlags.contains(.command), key == "w" {
            closePin()
        } else if event.modifierFlags.contains(.command), key == "0" {
            resetZoomAction()
        } else if event.modifierFlags.contains(.command), key == "e" {
            editPinAction()
        } else {
            super.keyDown(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let rawDelta = event.hasPreciseScrollingDeltas
            ? event.scrollingDeltaY * 0.006
            : event.scrollingDeltaY * 0.05
        let clampedDelta = max(-0.15, min(0.15, rawDelta))
        guard abs(clampedDelta) > 0.002 else { return }

        if event.modifierFlags.contains(.option) {
            alphaValue = max(0.15, min(1.0, alphaValue + clampedDelta))
            showTransientBadge("α \(Int((alphaValue * 100).rounded()))%")
            return
        }

        let newZoom = max(0.2, min(5.0, zoomScale * (1.0 + clampedDelta)))
        applyZoom(newZoom)
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(withTitle: L10n.editPin, action: #selector(editPinAction), keyEquivalent: "e")
        menu.addItem(withTitle: L10n.copyImage, action: #selector(copyAction), keyEquivalent: "c")
        menu.addItem(withTitle: L10n.saveImage, action: #selector(saveAction), keyEquivalent: "s")
        menu.addItem(withTitle: L10n.extractTextOCR, action: #selector(ocrAction), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.resetZoom, action: #selector(resetZoomAction), keyEquivalent: "0")

        let opacityMenu = NSMenu()
        for pct in [100, 80, 60, 40, 25] {
            let item = NSMenuItem(title: "\(pct)%", action: #selector(setOpacityAction(_:)), keyEquivalent: "")
            item.tag = pct
            item.target = self
            item.state = Int((alphaValue * 100).rounded()) == pct ? .on : .off
            opacityMenu.addItem(item)
        }
        let opacityItem = NSMenuItem(title: L10n.opacity, action: nil, keyEquivalent: "")
        opacityItem.submenu = opacityMenu
        menu.addItem(opacityItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.closePin, action: #selector(closePin), keyEquivalent: "w")

        for item in menu.items where item.target == nil {
            item.target = self
        }
        NSMenu.popUpContextMenu(menu, with: event, for: imageView)
    }

    private func applyZoom(_ newZoom: CGFloat) {
        zoomScale = newZoom
        let newW = max(32, (basePointSize.width * zoomScale).rounded())
        let newH = max(32, (basePointSize.height * zoomScale).rounded())
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let newFrame = CGRect(x: center.x - newW / 2, y: center.y - newH / 2, width: newW, height: newH)
        setFrame(newFrame, display: true)

        if newW >= 56 {
            showTransientBadge("\(Int((zoomScale * 100).rounded()))%")
        } else {
            zoomBadge.isHidden = true
        }
    }

    private func showTransientBadge(_ text: String) {
        guard frame.width >= 56 else { return }
        zoomBadge.stringValue = text
        zoomBadge.isHidden = false
        zoomHideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.zoomBadge.isHidden = true
        }
        zoomHideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    @objc private func editPinAction() {
        let currentFrame = self.frame
        let currentImage = self.cgImage
        self.orderOut(nil)
        CaptureSessionManager.shared.editPin(
            cgImage: currentImage,
            screenRect: currentFrame,
            onCancel: { [weak self] in
                self?.orderFront(nil)
            },
            onComplete: { [weak self] updatedImage in
                guard let self else { return }
                self.cgImage = updatedImage
                self.imageView.image = NSImage(cgImage: updatedImage, size: self.basePointSize)
                self.orderFront(nil)
            }
        )
    }

    @objc private func copyAction() {
        ImageHelpers.copyToClipboard(cgImage)
    }

    @objc private func saveAction() {
        ImageHelpers.saveWithPanel(cgImage)
    }

    @objc private func ocrAction() {
        Task {
            let result = await OCREngine.recognize(cgImage: cgImage)
            await MainActor.run {
                OCRResultWindow.show(result: result)
            }
        }
    }

    @objc private func resetZoomAction() {
        applyZoom(1.0)
    }

    @objc private func setOpacityAction(_ sender: NSMenuItem) {
        alphaValue = CGFloat(sender.tag) / 100.0
    }

    override func performClose(_ sender: Any?) {
        closePin()
    }

    override func close() {
        zoomHideWorkItem?.cancel()
        zoomHideWorkItem = nil
        let callback = onClose
        onClose = nil
        super.close()
        callback?()
    }

    @objc private func closePin() {
        close()
    }
}

import AppKit
import CoreGraphics

@MainActor
enum QuickCapture {
    private static var activeNotice: QuickNoticePanel?
    private static let fileDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return formatter
    }()

    static func captureDisplayUnderMouse() {
        let mouseLoc = NSEvent.mouseLocation
        Task {
            do {
                let captures = try await ScreenCaptureEngine.captureAllDisplays()
                guard let target = captures.first(where: { $0.screen.frame.contains(mouseLoc) }) ?? captures.first else {
                    return
                }
                await MainActor.run {
                    saveAndNotify(cgImage: target.cgImage, screen: target.screen)
                }
            } catch {
                // Permission alert already shown if needed
            }
        }
    }

    private static func saveAndNotify(cgImage: CGImage, screen: NSScreen) {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let format = CaptureImageFormat.default
        let baseName = "SoraShot_\(fileDateFormatter.string(from: Date()))"
        var fileURL = desktop.appendingPathComponent("\(baseName).\(format.fileExtension)")
        var suffix = 2
        while FileManager.default.fileExists(atPath: fileURL.path) {
            fileURL = desktop.appendingPathComponent("\(baseName)_\(suffix).\(format.fileExtension)")
            suffix += 1
        }

        guard let data = ImageHelpers.encode(cgImage, as: format) else {
            NSSound.beep()
            return
        }
        do {
            try data.write(to: fileURL)
        } catch {
            NSSound.beep()
            return
        }

        NSSound(named: "Glass")?.play()
        showNotice(title: L10n.quickCaptureSaved, subtitle: L10n.revealInFinder, fileURL: fileURL, on: screen)
    }

    private static func showNotice(title: String, subtitle: String, fileURL: URL, on screen: NSScreen) {
        activeNotice?.dismissNow()
        let panel = QuickNoticePanel(title: title, subtitle: subtitle, fileURL: fileURL, on: screen) {
            activeNotice = nil
        }
        activeNotice = panel
        panel.orderFront(nil)
    }
}

@MainActor
private final class QuickNoticePanel: NSPanel {
    private let fileURL: URL
    private let onDismiss: () -> Void
    private var dismissTimer: Timer?

    init(title: String, subtitle: String, fileURL: URL, on screen: NSScreen, onDismiss: @escaping () -> Void) {
        self.fileURL = fileURL
        self.onDismiss = onDismiss

        let width: CGFloat = 290
        let height: CGFloat = 60
        let vf = screen.visibleFrame
        let rect = NSRect(x: vf.maxX - width - 16, y: vf.maxY - height - 16, width: width, height: height)

        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let bg = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
        bg.material = .hudWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 10
        bg.layer?.masksToBounds = true

        let titleLbl = NSTextField(labelWithString: title)
        titleLbl.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLbl.frame = NSRect(x: 14, y: 31, width: width - 28, height: 18)

        let subLbl = NSTextField(labelWithString: subtitle)
        subLbl.font = .systemFont(ofSize: 11.5)
        subLbl.textColor = .secondaryLabelColor
        subLbl.frame = NSRect(x: 14, y: 12, width: width - 28, height: 16)

        bg.addSubview(titleLbl)
        bg.addSubview(subLbl)
        contentView = bg

        let click = NSClickGestureRecognizer(target: self, action: #selector(handleClick))
        bg.addGestureRecognizer(click)

        dismissTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }
    }

    @objc private func handleClick() {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        dismiss()
    }

    func dismissNow() {
        dismiss()
    }

    private func dismiss() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        close()
        onDismiss()
    }
}

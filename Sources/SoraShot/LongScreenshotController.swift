import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
final class LongScreenshotController {
    static let shared = LongScreenshotController()

    private static let maxFrames = 60
    private var region: CGRect = .zero
    private weak var targetScreen: NSScreen?
    private var frames: [CGImage] = []
    private var isAutoScrolling = false
    private var isCapturing = false
    private var isStitching = false
    private var sessionGeneration: UInt64 = 0
    private var captureTask: Task<Void, Never>?

    private var borderWindow: NSWindow?
    private var controlPanel: NSPanel?
    private var statusLabel: NSTextField?
    private var autoBtn: NSButton?
    private var finishBtn: NSButton?
    private var pollTimer: Timer?
    private var scrollTimer: Timer?
    private var lastFrameSignature: UInt64 = 0
    private var unchangedCount = 0
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?

    func start(region: CGRect, on screen: NSScreen) {
        stopAll()
        self.region = region
        self.targetScreen = screen
        self.frames = []
        self.lastFrameSignature = 0
        self.unchangedCount = 0
        self.isAutoScrolling = false

        showBorderWindow(around: region)
        showControlPanel(near: region, on: screen)
        installKeyMonitors()

        // Capture initial frame immediately
        captureNextFrameIfChanged()

        // Poll for manual scrolling changes
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.captureNextFrameIfChanged()
            }
        }
    }

    private func showBorderWindow(around region: CGRect) {
        let pad: CGFloat = 3
        let outer = region.insetBy(dx: -pad, dy: -pad)
        let win = NSWindow(
            contentRect: outer,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.level = .floating
        win.isOpaque = false
        win.backgroundColor = .clear
        win.ignoresMouseEvents = true
        win.hasShadow = false
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = NSView(frame: CGRect(origin: .zero, size: outer.size))
        view.wantsLayer = true
        view.layer?.borderColor = NSColor.systemCyan.cgColor
        view.layer?.borderWidth = 2.5
        view.layer?.cornerRadius = 2
        win.contentView = view
        win.orderFront(nil)
        borderWindow = win
    }

    private func showControlPanel(near region: CGRect, on screen: NSScreen) {
        let panelW: CGFloat = 370
        let panelH: CGFloat = 68
        var x = region.midX - panelW / 2
        x = max(screen.frame.minX + 8, min(screen.frame.maxX - panelW - 8, x))
        var y = region.minY - panelH - 12
        if y < screen.frame.minY + 8 {
            y = region.maxY + 12
        }
        if y + panelH > screen.frame.maxY - 8 {
            y = region.minY + 12
        }
        y = max(screen.frame.minY + 8, min(screen.frame.maxY - panelH - 8, y))

        let panel = NSPanel(
            contentRect: CGRect(x: x, y: y, width: panelW, height: panelH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false

        let effect = NSVisualEffectView(frame: CGRect(x: 0, y: 0, width: panelW, height: panelH))
        effect.material = .hudWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 10
        effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        effect.layer?.borderWidth = 1

        let label = NSTextField(labelWithString: "\(L10n.framesLabel): 0  •  \(L10n.manualScrollHint)")
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        statusLabel = label

        let auto = NSButton(title: L10n.autoScroll, target: self, action: #selector(toggleAutoScroll))
        auto.bezelStyle = .rounded
        autoBtn = auto

        let finish = NSButton(title: L10n.finishStitch, target: self, action: #selector(finishAction))
        finish.bezelStyle = .rounded
        if #available(macOS 11.0, *) {
            finish.bezelColor = .systemBlue
        }
        finishBtn = finish

        let cancel = NSButton(title: L10n.cancel, target: self, action: #selector(cancelAction))
        cancel.bezelStyle = .rounded

        let btnRow = NSStackView(views: [auto, finish, cancel])
        btnRow.orientation = .horizontal
        btnRow.spacing = 8
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        effect.addSubview(label)
        effect.addSubview(btnRow)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: effect.topAnchor, constant: 8),
            label.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12),

            btnRow.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 6),
            btnRow.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -12)
        ])

        panel.contentView = effect
        panel.orderFront(nil)
        controlPanel = panel
    }

    @objc private func toggleAutoScroll() {
        isAutoScrolling.toggle()
        autoBtn?.title = isAutoScrolling ? L10n.stopScroll : L10n.autoScroll

        scrollTimer?.invalidate()
        scrollTimer = nil

        if isAutoScrolling {
            if !AXIsProcessTrusted() {
                statusLabel?.stringValue = "\(L10n.framesLabel): \(frames.count)  •  Accessibility permission needed for auto-scroll"
            }
            // Move cursor to center of region and send smooth scroll wheel events
            scrollTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.sendScrollWheelStep()
                }
            }
        }
    }

    private func sendScrollWheelStep() {
        guard let screen = targetScreen else { return }
        if let panel = controlPanel, panel.frame.insetBy(dx: -16, dy: -16).contains(NSEvent.mouseLocation) {
            return
        }
        // Convert AppKit global coords (bottom-left) to CGEvent coords (top-left of primary display)
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cgPoint = CGPoint(x: region.midX, y: primaryHeight - region.midY)

        if let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: cgPoint, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
        if let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -180, wheel2: 0, wheel3: 0) {
            scroll.location = cgPoint
            scroll.post(tap: .cghidEventTap)
        }
    }

    private func captureNextFrameIfChanged() {
        guard !isCapturing, !isStitching,
              let screen = targetScreen,
              let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return }
        isCapturing = true
        let gen = sessionGeneration
        let rect = region
        let screenFrame = screen.frame
        let scaleFactor = screen.backingScaleFactor
        captureTask = Task {
            defer {
                Task { @MainActor in
                    if self.sessionGeneration == gen {
                        self.isCapturing = false
                    }
                }
            }
            do {
                let img = try await ScreenCaptureEngine.captureRegion(
                    globalRect: rect,
                    displayID: displayID,
                    screenFrame: screenFrame,
                    scaleFactor: scaleFactor
                )
                guard !Task.isCancelled else { return }
                let sig = ImageStitcher.quickSignature(img)
                await MainActor.run {
                    guard self.sessionGeneration == gen, !self.isStitching else { return }
                    if sig != self.lastFrameSignature {
                        self.lastFrameSignature = sig
                        self.unchangedCount = 0
                        self.frames.append(img)
                        if self.frames.count >= Self.maxFrames {
                            self.pollTimer?.invalidate()
                            self.pollTimer = nil
                            if self.isAutoScrolling { self.toggleAutoScroll() }
                            self.statusLabel?.stringValue = "\(L10n.framesLabel): \(self.frames.count)  •  Max frames reached (Return to finish)"
                        } else {
                            self.statusLabel?.stringValue = "\(L10n.framesLabel): \(self.frames.count)  •  \(L10n.manualScrollHint)"
                        }
                    } else if self.isAutoScrolling {
                        self.unchangedCount += 1
                        if self.unchangedCount >= 4 {
                            self.toggleAutoScroll()
                            let msg = AXIsProcessTrusted()
                                ? "Reached end (Return to finish)"
                                : "Accessibility permission needed for auto-scroll"
                            self.statusLabel?.stringValue = "\(L10n.framesLabel): \(self.frames.count)  •  \(msg)"
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    guard self.sessionGeneration == gen else { return }
                    self.statusLabel?.stringValue = "Capture error: \(error.localizedDescription)"
                }
            }
        }
    }

    @objc private func finishAction() {
        guard !isStitching else { return }
        let captured = frames
        guard !captured.isEmpty else {
            stopAll()
            return
        }

        isStitching = true
        let gen = sessionGeneration
        captureTask?.cancel()
        captureTask = nil
        isCapturing = false
        pollTimer?.invalidate()
        pollTimer = nil
        scrollTimer?.invalidate()
        scrollTimer = nil
        isAutoScrolling = false
        autoBtn?.isEnabled = false
        finishBtn?.isEnabled = false
        statusLabel?.stringValue = "Stitching \(captured.count) frames..."

        DispatchQueue.global(qos: .userInitiated).async {
            let stitched = ImageStitcher.stitch(frames: captured) ?? captured.first
            DispatchQueue.main.async {
                guard self.sessionGeneration == gen else { return }
                self.stopAll()
                if let finalImage = stitched {
                    ImageHelpers.copyToClipboard(finalImage)
                    PinWindowManager.shared.pin(cgImage: finalImage)
                }
            }
        }
    }

    @objc private func cancelAction() {
        stopAll()
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        if event.keyCode == 53 {
            Task { @MainActor in self.cancelAction() }
            return true
        } else if event.keyCode == 36 {
            Task { @MainActor in
                if !self.isStitching {
                    self.finishAction()
                }
            }
            return true
        }
        return false
    }

    private func installKeyMonitors() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyEvent(event) ? nil : event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            _ = self?.handleKeyEvent(event)
        }
    }

    private func stopAll() {
        sessionGeneration &+= 1
        captureTask?.cancel()
        captureTask = nil
        isCapturing = false
        isStitching = false
        frames.removeAll()
        lastFrameSignature = 0
        unchangedCount = 0

        if let local = localKeyMonitor {
            NSEvent.removeMonitor(local)
            localKeyMonitor = nil
        }
        if let global = globalKeyMonitor {
            NSEvent.removeMonitor(global)
            globalKeyMonitor = nil
        }
        pollTimer?.invalidate()
        pollTimer = nil
        scrollTimer?.invalidate()
        scrollTimer = nil
        isAutoScrolling = false
        borderWindow?.orderOut(nil)
        borderWindow?.close()
        borderWindow = nil
        controlPanel?.orderOut(nil)
        controlPanel?.close()
        controlPanel = nil
    }
}

enum ImageStitcher {
    static func quickSignature(_ image: CGImage) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        if let cfData = image.dataProvider?.data,
           let ptr = CFDataGetBytePtr(cfData) {
            let count = CFDataGetLength(cfData)
            guard count > 0 else { return 0 }
            let step = max(16, count / 1024) | 1
            var i = 0
            while i < count {
                hash ^= UInt64(ptr[i])
                hash &*= 1099511628211
                i += step
            }
            return hash
        }
        guard let data = rgbaBytes(from: image) else { return 0 }
        let step = max(16, data.count / 1024) | 1
        var i = 0
        while i < data.count {
            hash ^= UInt64(data[i])
            hash &*= 1099511628211
            i += step
        }
        return hash
    }

    static func stitch(frames: [CGImage]) -> CGImage? {
        guard let first = frames.first else { return nil }
        if frames.count == 1 { return first }

        let width = first.width
        let height = first.height
        guard width > 0, height > 0 else { return nil }

        struct Slice {
            let image: CGImage
            let startY: Int // top-down pixel offset in `image` to append
        }

        var slices: [Slice] = [Slice(image: first, startY: 0)]
        var prevBytes = rgbaBytes(from: first)

        var totalHeight = first.height
        let maxStitchedHeight = 30_000

        for frame in frames.dropFirst() {
            guard totalHeight < maxStitchedHeight else { break }
            guard frame.width == width, frame.height == height,
                  let nextBytes = rgbaBytes(from: frame) else { continue }

            if let prev = prevBytes {
                let overlap = findVerticalOverlap(prev: prev, next: nextBytes, width: width, height: height)
                if overlap > 0 && overlap < height - 2 {
                    slices.append(Slice(image: frame, startY: overlap))
                    totalHeight += height - overlap
                    prevBytes = nextBytes
                } else if overlap == 0 {
                    // No overlap found; append full frame so content isn't lost
                    slices.append(Slice(image: frame, startY: 0))
                    totalHeight += height
                    prevBytes = nextBytes
                }
            }
        }

        guard totalHeight > 0 else { return first }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: totalHeight,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return first
        }

        // Draw top-to-bottom in CGContext (which has origin bottom-left)
        var currentTopY = totalHeight
        for slice in slices {
            let sliceHeight = slice.image.height - slice.startY
            guard sliceHeight > 0 else { continue }
            let cropRect = CGRect(x: 0, y: slice.startY, width: width, height: sliceHeight)
            if let cropped = slice.image.cropping(to: cropRect) {
                currentTopY -= sliceHeight
                ctx.draw(cropped, in: CGRect(x: 0, y: currentTopY, width: width, height: sliceHeight))
            }
        }

        return ctx.makeImage()
    }

    private static func findVerticalOverlap(prev: [UInt8], next: [UInt8], width: Int, height: Int) -> Int {
        let bandHeight = min(48, max(16, height / 6))
        let lowerBandStartY = height - bandHeight - min(12, height / 16)
        guard lowerBandStartY > 0 else { return 0 }

        if let overlap = matchBand(prev: prev, next: next, width: width, height: height, bandStartY: lowerBandStartY, bandHeight: bandHeight) {
            if overlap < height {
                return overlap
            }
            // Lower band matched at same Y (possible sticky footer): check middle band to verify
            let midBandStartY = max(0, height / 2 - bandHeight / 2)
            if midBandStartY != lowerBandStartY,
               let midOverlap = matchBand(prev: prev, next: next, width: width, height: height, bandStartY: midBandStartY, bandHeight: bandHeight) {
                return midOverlap
            }
            return height
        }
        return 0
    }

    private static func matchBand(
        prev: [UInt8],
        next: [UInt8],
        width: Int,
        height: Int,
        bandStartY: Int,
        bandHeight: Int
    ) -> Int? {
        let strideBytes = width * 4
        // Compare middle 60% of width to ignore scrollbars
        let xStart = width / 5
        let xEnd = (width * 4) / 5
        let xStep = max(2, (xEnd - xStart) / 64)
        let yStep = 2

        var bestOffset = -1
        var bestSAD = Double.greatestFiniteMagnitude

        // Search where `bandStartY` appears in `next`
        let maxSearchY = height - bandHeight
        guard maxSearchY > 0 else { return nil }
        for candidateY in stride(from: 0, to: maxSearchY, by: 2) {
            var sad: Int = 0
            var samples: Int = 0
            for dy in stride(from: 0, to: bandHeight, by: yStep) {
                let pRow = (bandStartY + dy) * strideBytes
                let nRow = (candidateY + dy) * strideBytes
                for x in stride(from: xStart, to: xEnd, by: xStep) {
                    let idxP = pRow + x * 4
                    let idxN = nRow + x * 4
                    sad += abs(Int(prev[idxP]) - Int(next[idxN]))
                    sad += abs(Int(prev[idxP + 1]) - Int(next[idxN + 1]))
                    sad += abs(Int(prev[idxP + 2]) - Int(next[idxN + 2]))
                    samples += 3
                }
            }
            let avg = Double(sad) / Double(max(1, samples))
            if avg < bestSAD {
                bestSAD = avg
                bestOffset = candidateY
            }
        }

        guard bestSAD < 10.0, bestOffset >= 0 else { return nil }
        let delta = bandStartY - bestOffset
        if delta <= 2 { return height } // identical frame
        let overlap = height - delta
        return max(0, min(height, overlap))
    }

    private static func rgbaBytes(from image: CGImage) -> [UInt8]? {
        let w = image.width
        let h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return bytes
    }
}

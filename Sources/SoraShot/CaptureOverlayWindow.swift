import AppKit
import CoreGraphics

enum CaptureMode {
    case standard
    case ocrOnly
    case longScroll
    case editPin
}

@MainActor
final class CaptureSessionManager {
    static let shared = CaptureSessionManager()
    private var overlays: [CaptureOverlayWindow] = []
    private var sessionGeneration: Int = 0
    private var activePinCancel: (() -> Void)?

    func start(mode: CaptureMode) {
        closeAll()
        let generation = sessionGeneration
        Task {
            do {
                let captures = try await ScreenCaptureEngine.captureAllDisplays()
                guard !captures.isEmpty else { return }
                await MainActor.run {
                    guard self.sessionGeneration == generation else { return }
                    let windowFrames = ScreenCaptureEngine.onScreenWindowFrames()
                    self.presentOverlays(captures: captures, windowFrames: windowFrames, mode: mode)
                }
            } catch {
                // Permission alert already shown if needed
            }
        }
    }

    func editPin(
        cgImage: CGImage,
        screenRect: CGRect,
        onCancel: (() -> Void)? = nil,
        onComplete: @escaping (CGImage) -> Void
    ) {
        closeAll()
        let generation = sessionGeneration
        activePinCancel = onCancel
        Task { [weak self] in
            do {
                let captures = try await ScreenCaptureEngine.captureAllDisplays()
                guard !captures.isEmpty else {
                    await MainActor.run {
                        guard let self, self.sessionGeneration == generation else { return }
                        self.triggerPinCancel()
                    }
                    return
                }
                await MainActor.run {
                    guard let self, self.sessionGeneration == generation else { return }
                    let targetCap = captures.first(where: { $0.screen.frame.intersects(screenRect) }) ?? captures[0]
                    let win = CaptureOverlayWindow(
                        capture: targetCap,
                        windowFrames: [],
                        mode: .editPin,
                        initialSelectionGlobalRect: screenRect,
                        pinBaseImage: cgImage,
                        onPinEdited: { [weak self] updated in
                            self?.activePinCancel = nil
                            onComplete(updated)
                        }
                    ) { [weak self] in
                        self?.closeAll()
                    }
                    self.overlays.append(win)
                    NSApp.activate(ignoringOtherApps: true)
                    win.makeKeyAndOrderFront(nil)
                }
            } catch {
                await MainActor.run {
                    guard let self, self.sessionGeneration == generation else { return }
                    self.triggerPinCancel()
                }
            }
        }
    }

    private func triggerPinCancel() {
        let cancel = activePinCancel
        activePinCancel = nil
        cancel?()
    }

    private func presentOverlays(captures: [DisplayCapture], windowFrames: [WindowFrameInfo], mode: CaptureMode) {
        let mouseLoc = NSEvent.mouseLocation
        var keyTarget: CaptureOverlayWindow?
        for cap in captures {
            let win = CaptureOverlayWindow(capture: cap, windowFrames: windowFrames, mode: mode) { [weak self] in
                self?.closeAll()
            }
            overlays.append(win)
            win.orderFront(nil)
            if cap.screen.frame.contains(mouseLoc) {
                keyTarget = win
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        (keyTarget ?? overlays.first)?.makeKeyAndOrderFront(nil)
    }

    func closeAll() {
        sessionGeneration += 1
        let current = overlays
        overlays.removeAll()
        for w in current {
            w.stopTimers()
            w.orderOut(nil)
            w.close()
        }
        triggerPinCancel()
    }
}

private final class CaptureOverlayWindow: NSWindow {
    private let overlayView: CaptureOverlayView

    init(
        capture: DisplayCapture,
        windowFrames: [WindowFrameInfo],
        mode: CaptureMode,
        initialSelectionGlobalRect: CGRect? = nil,
        pinBaseImage: CGImage? = nil,
        onPinEdited: ((CGImage) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        let screenFrame = capture.screen.frame
        let localWindows: [(rect: CGRect, pid: pid_t)] = windowFrames.compactMap { info in
            let clipped = info.rect.intersection(screenFrame)
            guard !clipped.isNull, clipped.width >= 20, clipped.height >= 20 else { return nil }
            let local = CGRect(
                x: clipped.origin.x - screenFrame.origin.x,
                y: clipped.origin.y - screenFrame.origin.y,
                width: clipped.width,
                height: clipped.height
            )
            return (local, info.ownerPID)
        }
        let initialLocalSelection: CGRect? = initialSelectionGlobalRect.map { gr in
            CGRect(
                x: gr.origin.x - screenFrame.origin.x,
                y: gr.origin.y - screenFrame.origin.y,
                width: gr.width,
                height: gr.height
            )
        }
        self.overlayView = CaptureOverlayView(
            frame: CGRect(origin: .zero, size: screenFrame.size),
            capture: capture,
            windowRects: localWindows,
            mode: mode,
            initialSelectionRect: initialLocalSelection,
            pinBaseImage: pinBaseImage,
            onPinEdited: onPinEdited,
            onDismiss: onDismiss
        )

        super.init(
            contentRect: capture.screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        contentView = overlayView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        overlayView.handleKeyDown(event)
    }

    func stopTimers() {
        overlayView.stopTimers()
    }
}

private enum DragHandle: Int {
    case none = 0
    case move
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

private enum AnnotationDragMode {
    case none
    case move(lastPoint: CGPoint)
    case resize(handle: AnnotationResizeHandle)
}

private final class CaptureOverlayView: NSView, NSTextFieldDelegate {
    private let capture: DisplayCapture
    private let windowRects: [(rect: CGRect, pid: pid_t)]
    private let mode: CaptureMode
    private let pinBaseImage: CGImage?
    private let onPinEdited: ((CGImage) -> Void)?
    private let onDismiss: () -> Void

    private var hoveredWindowRect: CGRect?
    private var targetHoveredRect: CGRect?
    private var hoverHierarchy: [CGRect] = []
    private var hoverHierarchyIndex: Int = 0
    private var lastHoverQueryPoint: CGPoint = .zero
    private var hoverAnimTimer: Timer?
    private var selectionRect: CGRect = .zero
    private var hasSelection = false
    private var isSelecting = false
    private var selectAnchor: CGPoint = .zero
    private var activeHandle: DragHandle = .none
    private var dragStartPoint: CGPoint = .zero
    private var dragStartRect: CGRect = .zero

    private var cursorPoint: CGPoint = .zero
    private var lastHexColor: String = "#000000"
    private var trackingArea: NSTrackingArea?

    // Annotations
    private var currentTool: AnnotationTool = .none
    private var currentColor: NSColor = .systemRed
    private var currentLineWidth: CGFloat = 3.5
    private var currentFontSize: CGFloat = 18.0
    private var nextStepNumber: Int = 1
    private var annotations: [AnnotationItem] = []
    private var undoStack: [[AnnotationItem]] = []
    private var redoStack: [[AnnotationItem]] = []
    private var dragStartAnnotationsSnapshot: [AnnotationItem]?
    private var didMutateAnnotationInDrag = false
    private var activeAnnotation: AnnotationItem?
    private var selectedAnnotationIndex: Int?
    private var editingTextAnnotationIndex: Int?
    private var annotationDragMode: AnnotationDragMode = .none
    private weak var activeTextField: NSTextField?

    // Toolbar & Submenu
    private var toolbarView: NSVisualEffectView?
    private var toolbarStack: NSStackView?
    private var subToolbarView: NSVisualEffectView?
    private var subToolbarStack: NSStackView?
    private var undoButton: NSButton?
    private var redoButton: NSButton?
    private var toolButtons: [AnnotationTool: NSButton] = [:]
    private var sizeButtons: [NSButton] = []
    private var colorButtons: [NSButton] = []
    private let paletteColors: [NSColor] = [
        .systemRed, .systemOrange, .systemYellow, .systemGreen,
        .systemBlue, .systemPurple, .black, .white
    ]
    private let paletteNames = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Black", "White"]
    private let sizeNames = ["Small", "Medium", "Large"]
    private let sizePresets: [(lineWidth: CGFloat, fontSize: CGFloat, dotSize: CGFloat)] = [
        (2.0, 14.0, 5.0),
        (3.5, 18.0, 9.0),
        (6.5, 24.0, 13.0)
    ]

    init(
        frame: NSRect,
        capture: DisplayCapture,
        windowRects: [(rect: CGRect, pid: pid_t)],
        mode: CaptureMode,
        initialSelectionRect: CGRect? = nil,
        pinBaseImage: CGImage? = nil,
        onPinEdited: ((CGImage) -> Void)? = nil,
        onDismiss: @escaping () -> Void
    ) {
        self.capture = capture
        self.windowRects = windowRects
        self.mode = mode
        self.pinBaseImage = pinBaseImage
        self.onPinEdited = onPinEdited
        self.onDismiss = onDismiss
        let mouseScreen = NSEvent.mouseLocation
        let screenFrame = capture.screen.frame
        let initialPoint = CGPoint(
            x: max(0, min(frame.width, mouseScreen.x - screenFrame.origin.x)),
            y: max(0, min(frame.height, mouseScreen.y - screenFrame.origin.y))
        )
        self.cursorPoint = initialPoint
        super.init(frame: frame)
        if let initSel = initialSelectionRect, initSel.width > 4, initSel.height > 4 {
            self.selectionRect = initSel
            self.hasSelection = true
        } else {
            let initialWin = windowRect(at: initialPoint)
            self.hoveredWindowRect = initialWin
            self.targetHoveredRect = initialWin
        }
        wantsLayer = true
        if !hasSelection {
            updateElementHover(at: initialPoint, force: true)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopTimers()
        } else if hasSelection && mode == .editPin {
            showToolbar()
            applyToolSelection(.rect)
        }
    }

    func stopTimers() {
        hoverAnimTimer?.invalidate()
        hoverAnimTimer = nil
    }

    private func windowEntry(at point: CGPoint) -> (rect: CGRect, pid: pid_t)? {
        windowRects.first(where: { $0.rect.contains(point) })
    }

    private func windowRect(at point: CGPoint) -> CGRect? {
        windowEntry(at: point)?.rect
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        super.resetCursorRects()
        if !hasSelection || isSelecting {
            addCursorRect(bounds, cursor: .crosshair)
            return
        }
        if currentTool != .none {
            addCursorRect(bounds, cursor: .arrow)
            let toolCursor: NSCursor = (currentTool == .text) ? .iBeam : .crosshair
            addCursorRect(selectionRect, cursor: toolCursor)
            return
        }
        addCursorRect(bounds, cursor: .arrow)
        addCursorRect(selectionRect, cursor: .openHand)
        for (handle, pt) in handlePoints(for: selectionRect) {
            let rect = CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)
            addCursorRect(rect, cursor: cursor(forHandle: handle))
        }
    }

    private func cursor(forHandle handle: DragHandle) -> NSCursor {
        switch handle {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        case .topLeft, .topRight, .bottomLeft, .bottomRight: return .crosshair
        case .move: return .closedHand
        case .none: return .arrow
        }
    }

    private func cursor(for point: CGPoint) -> NSCursor {
        if !hasSelection || isSelecting { return .crosshair }
        if currentTool != .none {
            return selectionRect.contains(point) ? (currentTool == .text ? .iBeam : .crosshair) : .arrow
        }
        let handle = hitTestHandle(at: point)
        if handle != .none { return cursor(forHandle: handle) }
        return selectionRect.contains(point) ? .openHand : .arrow
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. Draw full-screen captured image
        ctx.draw(capture.cgImage, in: bounds)

        if hasSelection && !isSelecting && selectionRect.width > 1 && selectionRect.height > 1 {
            // 2. Finalized selection: dim outside, render annotations, border, handles, badge
            ctx.saveGState()
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.40).cgColor)
            ctx.beginPath()
            ctx.addRect(bounds)
            ctx.addRect(selectionRect)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()

            ctx.saveGState()
            ctx.clip(to: selectionRect)
            if let pinImg = pinBaseImage, mode == .editPin {
                ctx.draw(pinImg, in: selectionRect)
                ctx.saveGState()
                ctx.translateBy(x: selectionRect.origin.x, y: selectionRect.origin.y)
                let localAnns = (annotations + (activeAnnotation.map { [$0] } ?? [])).map { item -> AnnotationItem in
                    var copy = item
                    copy.translate(by: CGSize(width: -selectionRect.origin.x, height: -selectionRect.origin.y))
                    return copy
                }
                AnnotationRenderer.draw(
                    annotations: localAnns,
                    in: ctx,
                    baseCGImage: pinImg,
                    viewSize: selectionRect.size
                )
                if let selIdx = selectedAnnotationIndex, annotations.indices.contains(selIdx) {
                    var selCopy = annotations[selIdx]
                    selCopy.translate(by: CGSize(width: -selectionRect.origin.x, height: -selectionRect.origin.y))
                    AnnotationRenderer.drawSelectionBox(for: selCopy, in: ctx)
                }
                ctx.restoreGState()
            } else {
                AnnotationRenderer.draw(
                    annotations: annotations + (activeAnnotation.map { [$0] } ?? []),
                    in: ctx,
                    baseCGImage: capture.cgImage,
                    viewSize: bounds.size
                )
                if let selIdx = selectedAnnotationIndex, annotations.indices.contains(selIdx) {
                    AnnotationRenderer.drawSelectionBox(for: annotations[selIdx], in: ctx)
                }
            }
            ctx.restoreGState()

            ctx.setStrokeColor(NSColor.systemCyan.cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(selectionRect)

            if currentTool == .none && mode != .editPin {
                drawResizeHandles(in: ctx)
            }

            drawDimensionsBadge(in: ctx)
        } else if isSelecting && selectionRect.width > 1 && selectionRect.height > 1 {
            // macOS Cmd+Shift+4 style active drag selection: subtle tint inside + crisp dual border
            ctx.saveGState()
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.12).cgColor)
            ctx.fill(selectionRect)

            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(1.0)
            ctx.stroke(selectionRect.insetBy(dx: -0.5, dy: -0.5))

            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
            ctx.setLineWidth(1.0)
            ctx.stroke(selectionRect.insetBy(dx: 0.5, dy: 0.5))
            ctx.restoreGState()

            drawCursorIndicator(in: ctx, selectionSize: selectionRect.size)
        } else {
            if let winRect = hoveredWindowRect {
                ctx.saveGState()
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.32).cgColor)
                ctx.beginPath()
                ctx.addRect(bounds)
                ctx.addRect(winRect)
                ctx.fillPath(using: .evenOdd)

                ctx.setFillColor(NSColor.systemCyan.withAlphaComponent(0.08).cgColor)
                ctx.fill(winRect)
                ctx.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.95).cgColor)
                ctx.setLineWidth(2.0)
                ctx.stroke(winRect.insetBy(dx: 1.0, dy: 1.0))
                ctx.restoreGState()
                drawCursorIndicator(in: ctx, selectionSize: winRect.size)
            } else {
                drawCursorIndicator(in: ctx, selectionSize: nil)
            }
        }
    }

    private func drawCursorIndicator(in ctx: CGContext, selectionSize: CGSize?) {
        switch CaptureCursorStyle.default {
        case .macCrosshair:
            drawMacCrosshairReadout(in: ctx, selectionSize: selectionSize)
        case .magnifier:
            lastHexColor = MagnifierDrawer.drawMagnifier(
                in: ctx,
                cursorPoint: cursorPoint,
                viewSize: bounds.size,
                baseCGImage: capture.cgImage,
                selectionSize: selectionSize
            )
        }
    }

    private func drawMacCrosshairReadout(in ctx: CGContext, selectionSize: CGSize?) {
        let line1: String
        let line2: String
        if let s = selectionSize {
            line1 = "\(Int(s.width))"
            line2 = "\(Int(s.height))"
        } else {
            line1 = "\(Int(cursorPoint.x))"
            line2 = "\(Int(bounds.height - cursorPoint.y))"
        }

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 2.0

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
            .shadow: shadow
        ]

        let text = "\(line1)\n\(line2)" as NSString
        let textSize = text.size(withAttributes: attrs)

        var origin = CGPoint(x: cursorPoint.x + 14, y: cursorPoint.y - textSize.height - 10)
        if origin.x + textSize.width + 6 > bounds.width {
            origin.x = cursorPoint.x - textSize.width - 14
        }
        if origin.y < 6 {
            origin.y = cursorPoint.y + 14
        }

        text.draw(at: origin, withAttributes: attrs)
    }

    private func drawResizeHandles(in ctx: CGContext) {
        let pts = handlePoints(for: selectionRect)
        for (_, pt) in pts {
            let r = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: r)
            ctx.setStrokeColor(NSColor.systemCyan.cgColor)
            ctx.setLineWidth(1.2)
            ctx.strokeEllipse(in: r)
        }
    }

    private func drawDimensionsBadge(in ctx: CGContext) {
        let w = Int(selectionRect.width)
        let h = Int(selectionRect.height)
        let text = "\(w) × \(h)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        var badgeRect = CGRect(
            x: selectionRect.minX,
            y: selectionRect.maxY + 6,
            width: size.width + 14,
            height: size.height + 6
        )
        if badgeRect.maxX > bounds.width - 6 {
            badgeRect.origin.x = max(6, bounds.width - badgeRect.width - 6)
        }
        if badgeRect.origin.x < 6 {
            badgeRect.origin.x = 6
        }
        if badgeRect.maxY > bounds.height - 6 {
            badgeRect.origin.y = selectionRect.maxY - badgeRect.height - 6
        }
        let path = CGPath(roundedRect: badgeRect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.75).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        (text as NSString).draw(at: CGPoint(x: badgeRect.minX + 7, y: badgeRect.minY + 3), withAttributes: attrs)
    }

    // MARK: - Element Hover & Smooth Animation

    private func updateElementHover(at point: CGPoint, force: Bool = false) {
        let dist = hypot(point.x - lastHoverQueryPoint.x, point.y - lastHoverQueryPoint.y)
        guard force || dist >= 4.0 else { return }
        lastHoverQueryPoint = point

        let entry = windowEntry(at: point)
        let winFallback = windowRect(at: point)
        let pid = entry?.pid ?? 0
        let screenFrame = capture.screen.frame

        ElementDetector.shared.findHierarchy(
            at: point,
            screenFrame: screenFrame,
            ownerPID: pid,
            windowRect: winFallback
        ) { [weak self] rects in
            guard let self, !self.hasSelection, !self.isSelecting else { return }
            self.hoverHierarchy = rects
            if let win = winFallback,
               let winIdx = rects.firstIndex(where: {
                   abs($0.origin.x - win.origin.x) < 2 &&
                   abs($0.origin.y - win.origin.y) < 2 &&
                   abs($0.width - win.width) < 2 &&
                   abs($0.height - win.height) < 2
               }) {
                self.hoverHierarchyIndex = winIdx
                self.setTargetHoveredRect(rects[winIdx])
            } else {
                self.hoverHierarchyIndex = 0
                self.setTargetHoveredRect(rects.first ?? winFallback)
            }
        }
    }

    private func setTargetHoveredRect(_ rect: CGRect?) {
        targetHoveredRect = rect
        guard let target = rect else {
            hoveredWindowRect = nil
            hoverAnimTimer?.invalidate()
            hoverAnimTimer = nil
            needsDisplay = true
            return
        }
        if hoveredWindowRect == nil {
            hoveredWindowRect = target
            needsDisplay = true
            return
        }
        if hoverAnimTimer == nil {
            hoverAnimTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.stepHoverAnimation()
                }
            }
        }
    }

    private func stepHoverAnimation() {
        guard !hasSelection, !isSelecting,
              let cur = hoveredWindowRect,
              let tgt = targetHoveredRect else {
            hoverAnimTimer?.invalidate()
            hoverAnimTimer = nil
            return
        }
        let k: CGFloat = 0.32
        let nx = cur.origin.x + (tgt.origin.x - cur.origin.x) * k
        let ny = cur.origin.y + (tgt.origin.y - cur.origin.y) * k
        let nw = cur.size.width + (tgt.size.width - cur.size.width) * k
        let nh = cur.size.height + (tgt.size.height - cur.size.height) * k
        let next = CGRect(x: nx, y: ny, width: nw, height: nh)

        if abs(next.origin.x - tgt.origin.x) < 0.5 &&
           abs(next.origin.y - tgt.origin.y) < 0.5 &&
           abs(next.size.width - tgt.size.width) < 0.5 &&
           abs(next.size.height - tgt.size.height) < 0.5 {
            hoveredWindowRect = tgt
            hoverAnimTimer?.invalidate()
            hoverAnimTimer = nil
        } else {
            hoveredWindowRect = next
        }
        needsDisplay = true
    }

    // MARK: - Mouse Events

    override func mouseMoved(with event: NSEvent) {
        cursorPoint = convert(event.locationInWindow, from: nil)
        if !hasSelection || isSelecting {
            if window?.isKeyWindow == false {
                window?.makeKey()
            }
            if !hasSelection && !isSelecting {
                updateElementHover(at: cursorPoint)
            }
            needsDisplay = true
        }
        cursor(for: cursorPoint).set()
    }

    override func scrollWheel(with event: NSEvent) {
        if !hasSelection && !isSelecting && !hoverHierarchy.isEmpty {
            let raw = event.scrollingDeltaY
            guard abs(raw) > 0.2 else { return }
            let delta = event.isDirectionInvertedFromDevice ? -raw : raw
            if delta > 0 {
                hoverHierarchyIndex = min(hoverHierarchy.count - 1, hoverHierarchyIndex + 1)
            } else {
                hoverHierarchyIndex = max(0, hoverHierarchyIndex - 1)
            }
            setTargetHoveredRect(hoverHierarchy[hoverHierarchyIndex])
            return
        }
        if hasSelection, let idx = selectedAnnotationIndex, annotations.indices.contains(idx) {
            let delta = event.scrollingDeltaY
            guard abs(delta) > 0.2 else { return }
            let step: CGFloat = delta > 0 ? 0.5 : -0.5
            pushUndoSnapshot(annotations)
            if annotations[idx].tool == .text {
                annotations[idx].fontSize = max(10, min(72, annotations[idx].fontSize + step * 2))
            } else {
                annotations[idx].lineWidth = max(1.0, min(20.0, annotations[idx].lineWidth + step))
            }
            needsDisplay = true
            return
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        commitActiveTextFieldIfNeeded()
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt

        if !hasSelection {
            isSelecting = true
            hasSelection = true
            selectAnchor = pt
            selectionRect = CGRect(origin: pt, size: .zero)
            toolbarView?.isHidden = true
            subToolbarView?.isHidden = true
            needsDisplay = true
            return
        }

        // Post-draw annotation selection / move / resize / double-click text edit
        if selectionRect.contains(pt) {
            if let selIdx = selectedAnnotationIndex, annotations.indices.contains(selIdx) {
                if let handle = annotations[selIdx].hitTestHandle(pt) {
                    dragStartAnnotationsSnapshot = annotations
                    didMutateAnnotationInDrag = false
                    annotationDragMode = .resize(handle: handle)
                    needsDisplay = true
                    return
                }
                if annotations[selIdx].hitTest(pt) {
                    if event.clickCount == 2 && annotations[selIdx].tool == .text {
                        beginTextInput(at: annotations[selIdx].startPoint, editingIndex: selIdx)
                        return
                    }
                    dragStartAnnotationsSnapshot = annotations
                    didMutateAnnotationInDrag = false
                    annotationDragMode = .move(lastPoint: pt)
                    needsDisplay = true
                    return
                }
            }

            if let hitIdx = annotations.indices.reversed().first(where: { idx in
                (currentTool == .none || annotations[idx].tool == currentTool) && annotations[idx].hitTest(pt)
            }) {
                selectedAnnotationIndex = hitIdx
                if event.clickCount == 2 && annotations[hitIdx].tool == .text {
                    beginTextInput(at: annotations[hitIdx].startPoint, editingIndex: hitIdx)
                    return
                }
                dragStartAnnotationsSnapshot = annotations
                didMutateAnnotationInDrag = false
                annotationDragMode = .move(lastPoint: pt)
                needsDisplay = true
                return
            } else if selectedAnnotationIndex != nil {
                selectedAnnotationIndex = nil
                needsDisplay = true
            }
        }

        // If annotation tool is active and click is inside selection
        if currentTool != .none && selectionRect.contains(pt) {
            if currentTool == .text {
                beginTextInput(at: pt)
                return
            }
            if currentTool == .stepNumber {
                let item = AnnotationItem(
                    tool: .stepNumber,
                    startPoint: pt,
                    endPoint: pt,
                    stepNumber: nextStepNumber,
                    color: currentColor,
                    lineWidth: currentLineWidth,
                    fontSize: currentFontSize
                )
                pushUndoSnapshot(annotations)
                nextStepNumber += 1
                annotations.append(item)
                needsDisplay = true
                return
            }
            let item = AnnotationItem(
                tool: currentTool,
                startPoint: pt,
                endPoint: pt,
                points: currentTool == .brush ? [pt] : [],
                color: currentColor,
                lineWidth: currentLineWidth,
                fontSize: currentFontSize
            )
            activeAnnotation = item
            needsDisplay = true
            return
        }

        // Check resize handles or move (only when no annotation tool is active and not in editPin mode)
        if currentTool == .none && mode != .editPin {
            let handle = hitTestHandle(at: pt)
            if handle != .none {
                activeHandle = handle
                dragStartPoint = pt
                dragStartRect = selectionRect
                toolbarView?.isHidden = true
                subToolbarView?.isHidden = true
                cursor(forHandle: handle).set()
                return
            } else if selectionRect.contains(pt) {
                activeHandle = .move
                dragStartPoint = pt
                dragStartRect = selectionRect
                toolbarView?.isHidden = true
                subToolbarView?.isHidden = true
                NSCursor.closedHand.set()
                return
            }
        }

        // Clicking outside selectionRect starts a fresh selection (not in editPin mode)
        if mode != .editPin && !selectionRect.contains(pt) {
            isSelecting = true
            hasSelection = true
            selectAnchor = pt
            selectionRect = CGRect(origin: pt, size: .zero)
            annotations.removeAll()
            undoStack.removeAll()
            redoStack.removeAll()
            selectedAnnotationIndex = nil
            nextStepNumber = 1
            applyToolSelection(.none)
            toolbarView?.isHidden = true
            subToolbarView?.isHidden = true
            NSCursor.crosshair.set()
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = clampToBounds(convert(event.locationInWindow, from: nil))
        cursorPoint = pt

        if isSelecting {
            selectionRect = CGRect(
                x: min(selectAnchor.x, pt.x),
                y: min(selectAnchor.y, pt.y),
                width: abs(pt.x - selectAnchor.x),
                height: abs(pt.y - selectAnchor.y)
            )
            needsDisplay = true
            return
        }

        if let selIdx = selectedAnnotationIndex, annotations.indices.contains(selIdx) {
            switch annotationDragMode {
            case .move(let lastPt):
                let delta = CGSize(width: pt.x - lastPt.x, height: pt.y - lastPt.y)
                if abs(delta.width) > 0.01 || abs(delta.height) > 0.01 {
                    didMutateAnnotationInDrag = true
                }
                annotations[selIdx].translate(by: delta)
                annotationDragMode = .move(lastPoint: pt)
                needsDisplay = true
                return
            case .resize(let handle):
                didMutateAnnotationInDrag = true
                annotations[selIdx].resize(handle: handle, to: pt)
                needsDisplay = true
                return
            case .none:
                break
            }
        }

        if var ann = activeAnnotation {
            if ann.tool == .brush {
                ann.points.append(pt)
            } else {
                ann.endPoint = pt
            }
            activeAnnotation = ann
            needsDisplay = true
            return
        }

        if activeHandle != .none {
            updateSelection(with: activeHandle, to: pt)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        if case .none = annotationDragMode {} else {
            annotationDragMode = .none
            if didMutateAnnotationInDrag, let snap = dragStartAnnotationsSnapshot {
                pushUndoSnapshot(snap)
            }
            dragStartAnnotationsSnapshot = nil
            didMutateAnnotationInDrag = false
            needsDisplay = true
            return
        }

        if isSelecting {
            isSelecting = false
            if selectionRect.width < 6 || selectionRect.height < 6 {
                if let winRect = hoveredWindowRect ?? windowRect(at: selectAnchor) {
                    selectionRect = winRect
                    hasSelection = true
                    hoveredWindowRect = nil
                    hoverAnimTimer?.invalidate()
                    hoverAnimTimer = nil
                } else {
                    hasSelection = false
                    selectionRect = .zero
                    updateElementHover(at: cursorPoint, force: true)
                    window?.invalidateCursorRects(for: self)
                    needsDisplay = true
                    return
                }
            }
            if mode == .ocrOnly {
                performOCRAndDismiss()
                return
            }
            if mode == .longScroll {
                performLongScrollAndDismiss()
                return
            }
            window?.invalidateCursorRects(for: self)
            showToolbar()
            needsDisplay = true
            return
        }

        if let ann = activeAnnotation {
            pushUndoSnapshot(annotations)
            annotations.append(ann)
            activeAnnotation = nil
            needsDisplay = true
            return
        }

        if activeHandle != .none {
            activeHandle = .none
            window?.invalidateCursorRects(for: self)
            cursor(for: cursorPoint).set()
            showToolbar()
            needsDisplay = true
        }
    }

    // MARK: - Keyboard

    func handleKeyDown(_ event: NSEvent) {
        if activeTextField != nil {
            if event.keyCode == 53 { // Esc cancels text input
                activeTextField?.removeFromSuperview()
                activeTextField = nil
                editingTextAnnotationIndex = nil
                window?.makeFirstResponder(self)
            }
            return
        }

        let cmd = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 53 { // Esc step-back: deselect annotation -> exit tool -> clear selection -> dismiss
            if selectedAnnotationIndex != nil {
                selectedAnnotationIndex = nil
                needsDisplay = true
                return
            }
            if currentTool != .none {
                applyToolSelection(.none)
                return
            }
            if hasSelection && mode != .editPin {
                hasSelection = false
                isSelecting = false
                selectionRect = .zero
                annotations.removeAll()
                undoStack.removeAll()
                redoStack.removeAll()
                selectedAnnotationIndex = nil
                nextStepNumber = 1
                toolbarView?.isHidden = true
                subToolbarView?.isHidden = true
                hoveredWindowRect = windowRect(at: cursorPoint)
                window?.invalidateCursorRects(for: self)
                cursor(for: cursorPoint).set()
                needsDisplay = true
                return
            }
            onDismiss()
            return
        }

        if !hasSelection && event.keyCode == 48 && !hoverHierarchy.isEmpty { // Tab cycles element/window/screen
            hoverHierarchyIndex = (hoverHierarchyIndex + 1) % hoverHierarchy.count
            setTargetHoveredRect(hoverHierarchy[hoverHierarchyIndex])
            return
        }

        if !hasSelection && key == "c" && !cmd && CaptureCursorStyle.default == .magnifier {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(lastHexColor, forType: .string)
            onDismiss()
            return
        }

        guard hasSelection else { return }

        if (event.keyCode == 51 || event.keyCode == 117),
           let idx = selectedAnnotationIndex, annotations.indices.contains(idx) {
            pushUndoSnapshot(annotations)
            annotations.remove(at: idx)
            selectedAnnotationIndex = nil
            needsDisplay = true
            return
        }

        if let idx = selectedAnnotationIndex, annotations.indices.contains(idx),
           [123, 124, 125, 126].contains(Int(event.keyCode)) {
            pushUndoSnapshot(annotations)
            let step: CGFloat = shift ? 10.0 : 1.0
            switch Int(event.keyCode) {
            case 123: annotations[idx].translate(by: CGSize(width: -step, height: 0))
            case 124: annotations[idx].translate(by: CGSize(width: step, height: 0))
            case 125: annotations[idx].translate(by: CGSize(width: 0, height: -step))
            case 126: annotations[idx].translate(by: CGSize(width: 0, height: step))
            default: break
            }
            needsDisplay = true
            return
        }

        if event.keyCode == 36 || (cmd && key == "c") { // Return or Cmd+C
            copyAndDismiss()
        } else if cmd && key == "s" {
            saveAndDismiss()
        } else if cmd && key == "p" {
            pinAndDismiss()
        } else if cmd && key == "o" {
            performOCRAndDismiss()
        } else if cmd && shift && key == "z" {
            redoAction()
        } else if cmd && key == "z" {
            undoAction()
        } else if !cmd {
            switch key {
            case "1", "r": toggleOrSelectTool(.rect)
            case "2", "o": toggleOrSelectTool(.circle)
            case "3", "a": toggleOrSelectTool(.arrow)
            case "4", "b": toggleOrSelectTool(.brush)
            case "5", "t": toggleOrSelectTool(.text)
            case "6", "n": toggleOrSelectTool(.stepNumber)
            case "7", "m": toggleOrSelectTool(.mosaic)
            case "8", "l": toggleOrSelectTool(.blur)
            case "v", "0": applyToolSelection(.none)
            default: break
            }
        }
    }

    // MARK: - Text Input

    private func beginTextInput(at point: CGPoint, editingIndex: Int? = nil) {
        editingTextAnnotationIndex = editingIndex
        let existing = editingIndex.flatMap { annotations.indices.contains($0) ? annotations[$0] : nil }
        let fontSz = existing?.fontSize ?? currentFontSize
        let txtColor = existing?.color ?? currentColor

        let fieldH = max(32, fontSz + 14)
        let clampedX = max(8, min(bounds.width - 128, point.x))
        let fieldW = min(220, max(120, bounds.width - clampedX - 8))
        let clampedY = max(8, min(bounds.height - fieldH - 8, point.y - fieldH / 2))

        let field = NSTextField(frame: CGRect(x: clampedX, y: clampedY, width: fieldW, height: fieldH))
        field.font = .systemFont(ofSize: fontSz, weight: .semibold)
        field.textColor = txtColor
        field.stringValue = existing?.text ?? ""
        field.backgroundColor = (txtColor == .black)
            ? NSColor.white.withAlphaComponent(0.85)
            : NSColor.black.withAlphaComponent(0.65)
        field.isBezeled = true
        field.focusRingType = .none
        field.delegate = self
        addSubview(field)
        window?.makeFirstResponder(field)
        activeTextField = field
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitActiveTextFieldIfNeeded()
            return true
        }
        return false
    }

    private func commitActiveTextFieldIfNeeded() {
        guard let field = activeTextField else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let origin = CGPoint(x: field.frame.origin.x + 2, y: field.frame.origin.y + 4)
        field.removeFromSuperview()
        activeTextField = nil
        let editIdx = editingTextAnnotationIndex
        editingTextAnnotationIndex = nil
        window?.makeFirstResponder(self)

        if let idx = editIdx, annotations.indices.contains(idx) {
            if text.isEmpty {
                pushUndoSnapshot(annotations)
                annotations.remove(at: idx)
                selectedAnnotationIndex = nil
            } else if annotations[idx].text != text {
                pushUndoSnapshot(annotations)
                annotations[idx].text = text
            }
            needsDisplay = true
        } else if !text.isEmpty {
            let item = AnnotationItem(
                tool: .text,
                startPoint: origin,
                endPoint: origin,
                text: text,
                color: currentColor,
                lineWidth: currentLineWidth,
                fontSize: currentFontSize
            )
            pushUndoSnapshot(annotations)
            annotations.append(item)
            needsDisplay = true
        }
    }

    // MARK: - Toolbar & Submenu

    private func showToolbar() {
        if toolbarView == nil {
            buildToolbar()
        }
        if subToolbarView == nil {
            buildSubToolbar()
        }
        guard let bar = toolbarView, let barStack = toolbarStack,
              let sub = subToolbarView, let subStack = subToolbarStack else { return }

        let barSize = barStack.fittingSize
        var x = selectionRect.maxX - barSize.width
        x = max(8, min(bounds.width - barSize.width - 8, x))

        let showSub = currentTool != .none && currentTool != .mosaic && currentTool != .blur
        let subRaw = subStack.fittingSize
        let subSize = CGSize(width: max(296, subRaw.width), height: max(36, subRaw.height))
        let neededHeight = barSize.height + (showSub ? (subSize.height + 6) : 0)

        var y = selectionRect.minY - barSize.height - 8
        var subBelow = true
        if y - (showSub ? (subSize.height + 6) : 0) < 8 {
            y = selectionRect.maxY + 8
            subBelow = false
        }
        if y + neededHeight > bounds.height - 8 {
            y = selectionRect.minY + 8
            subBelow = false
        }
        y = max(8, min(bounds.height - barSize.height - 8, y))

        bar.frame = CGRect(origin: CGPoint(x: x, y: y), size: barSize)
        bar.isHidden = false

        if showSub {
            var subY = subBelow ? (y - subSize.height - 6) : (y + barSize.height + 6)
            subY = max(8, min(bounds.height - subSize.height - 8, subY))
            let subX = max(8, min(bounds.width - subSize.width - 8, bar.frame.minX))
            sub.frame = CGRect(origin: CGPoint(x: subX, y: subY), size: subSize)
            sub.isHidden = false
        } else {
            sub.isHidden = true
        }
        refreshUndoRedoButtons()
    }

    private var isDarkAppearance: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private var toolbarIconColor: NSColor {
        isDarkAppearance ? .white : NSColor(calibratedWhite: 0.12, alpha: 1.0)
    }

    private var toolbarAccentColor: NSColor {
        isDarkAppearance ? .systemCyan : .systemBlue
    }

    private func makeToolbarEffectView(frame: CGRect) -> NSVisualEffectView {
        let dark = isDarkAppearance
        let effect = NSVisualEffectView(frame: frame)
        effect.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        effect.material = dark ? .hudWindow : .popover
        effect.blendingMode = .withinWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.backgroundColor = (dark
            ? NSColor(calibratedWhite: 0.13, alpha: 0.94)
            : NSColor(calibratedWhite: 0.97, alpha: 0.95)).cgColor
        effect.layer?.cornerRadius = 8
        effect.layer?.borderColor = (dark
            ? NSColor.white.withAlphaComponent(0.20)
            : NSColor.black.withAlphaComponent(0.15)).cgColor
        effect.layer?.borderWidth = 1
        return effect
    }

    private func buildToolbar() {
        let effect = makeToolbarEffectView(frame: CGRect(x: 0, y: 0, width: 600, height: 38))

        let stack = NSStackView(frame: effect.bounds)
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        stack.autoresizingMask = [.width, .height]

        let tools: [(AnnotationTool, String, String)] = [
            (.rect, "rectangle", "\(L10n.toolRect) (1 / R)"),
            (.circle, "circle", "\(L10n.toolCircle) (2 / O)"),
            (.arrow, "arrow.up.right", "\(L10n.toolArrow) (3 / A)"),
            (.brush, "scribble", "\(L10n.toolBrush) (4 / B)"),
            (.text, "textformat", "\(L10n.toolText) (5 / T)"),
            (.stepNumber, "1.circle", "\(L10n.toolStep) (6 / N)"),
            (.mosaic, "checkerboard.rectangle", "\(L10n.toolMosaic) (7 / M)"),
            (.blur, "aqi.medium", "\(L10n.toolBlur) (8 / L)")
        ]

        for (tool, symbol, tip) in tools {
            let btn = makeIconButton(symbol: symbol, tooltip: tip, action: #selector(selectTool(_:)))
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 5
            btn.tag = toolTag(tool)
            toolButtons[tool] = btn
            stack.addArrangedSubview(btn)
        }

        stack.addArrangedSubview(makeSeparator())

        let undoBtn = makeIconButton(symbol: "arrow.uturn.backward", tooltip: "\(L10n.undo) (⌘Z)", action: #selector(undoAction))
        undoButton = undoBtn
        stack.addArrangedSubview(undoBtn)

        let redoBtn = makeIconButton(symbol: "arrow.uturn.forward", tooltip: "\(L10n.redo) (⇧⌘Z)", action: #selector(redoAction))
        redoButton = redoBtn
        stack.addArrangedSubview(redoBtn)

        stack.addArrangedSubview(makeSeparator())

        let ocrBtn = makeTextActionButton(title: L10n.ocr, symbol: "text.viewfinder", action: #selector(ocrClicked))
        ocrBtn.toolTip = "\(L10n.ocr) (⌘O)"
        stack.addArrangedSubview(ocrBtn)

        let pinBtn = makeTextActionButton(title: L10n.pin, symbol: "pin.fill", action: #selector(pinClicked))
        pinBtn.toolTip = "\(L10n.pin) (⌘P)"
        stack.addArrangedSubview(pinBtn)

        stack.addArrangedSubview(makeIconButton(symbol: "square.and.arrow.down", tooltip: "\(L10n.save) (⌘S)", action: #selector(saveClicked)))
        stack.addArrangedSubview(makeIconButton(symbol: "xmark", tooltip: "\(L10n.cancel) (Esc)", action: #selector(cancelClicked)))

        let copyBtn = NSButton(title: L10n.copy, target: self, action: #selector(copyClicked))
        copyBtn.bezelStyle = .rounded
        copyBtn.keyEquivalent = "\r"
        copyBtn.toolTip = "\(L10n.copy) (Return / ⌘C)"
        if #available(macOS 11.0, *) {
            copyBtn.bezelColor = .systemBlue
        }
        stack.addArrangedSubview(copyBtn)

        effect.addSubview(stack)
        addSubview(effect)
        toolbarView = effect
        toolbarStack = stack
        refreshUndoRedoButtons()
    }

    private func buildSubToolbar() {
        let effect = makeToolbarEffectView(frame: CGRect(x: 0, y: 0, width: 320, height: 36))

        let stack = NSStackView(frame: effect.bounds)
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        stack.autoresizingMask = [.width, .height]

        // 3 size dots (Small, Medium, Large)
        for (idx, preset) in sizePresets.enumerated() {
            let btn = NSButton(frame: CGRect(x: 0, y: 0, width: 26, height: 26))
            btn.title = ""
            btn.isBordered = false
            btn.wantsLayer = true
            btn.layer?.cornerRadius = 5
            btn.tag = idx
            btn.target = self
            btn.action = #selector(selectSize(_:))
            btn.toolTip = sizeNames[idx]
            btn.setAccessibilityLabel(sizeNames[idx])
            btn.widthAnchor.constraint(equalToConstant: 26).isActive = true
            btn.heightAnchor.constraint(equalToConstant: 26).isActive = true

            let dot = NSView()
            dot.wantsLayer = true
            dot.layer?.cornerRadius = preset.dotSize / 2
            dot.translatesAutoresizingMaskIntoConstraints = false
            btn.addSubview(dot)
            NSLayoutConstraint.activate([
                dot.centerXAnchor.constraint(equalTo: btn.centerXAnchor),
                dot.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
                dot.widthAnchor.constraint(equalToConstant: preset.dotSize),
                dot.heightAnchor.constraint(equalToConstant: preset.dotSize)
            ])

            sizeButtons.append(btn)
            stack.addArrangedSubview(btn)
        }

        stack.addArrangedSubview(makeSeparator())

        // 8 square color swatches
        for (idx, col) in paletteColors.enumerated() {
            let swatch = NSButton(frame: CGRect(x: 0, y: 0, width: 22, height: 22))
            swatch.title = ""
            swatch.isBordered = false
            swatch.wantsLayer = true
            swatch.layer?.backgroundColor = col.cgColor
            swatch.layer?.cornerRadius = 4
            swatch.tag = idx
            swatch.target = self
            swatch.action = #selector(selectColor(_:))
            swatch.toolTip = paletteNames[idx]
            swatch.setAccessibilityLabel(paletteNames[idx])
            swatch.widthAnchor.constraint(equalToConstant: 22).isActive = true
            swatch.heightAnchor.constraint(equalToConstant: 22).isActive = true
            colorButtons.append(swatch)
            stack.addArrangedSubview(swatch)
        }

        effect.addSubview(stack)
        addSubview(effect)
        effect.isHidden = true
        subToolbarView = effect
        subToolbarStack = stack
        refreshSubToolbarAppearance()
    }

    private func refreshSubToolbarAppearance() {
        for (idx, btn) in sizeButtons.enumerated() {
            let isSelected = abs(sizePresets[idx].lineWidth - currentLineWidth) < 0.1
            btn.layer?.backgroundColor = isSelected ? NSColor.systemCyan.withAlphaComponent(0.28).cgColor : NSColor.clear.cgColor
            if let dot = btn.subviews.first {
                dot.layer?.backgroundColor = currentColor.cgColor
            }
        }
        for (idx, btn) in colorButtons.enumerated() {
            let isSelected = paletteColors[idx] == currentColor
            btn.layer?.borderWidth = isSelected ? 2.2 : 1.0
            btn.layer?.borderColor = isSelected
                ? toolbarAccentColor.cgColor
                : (isDarkAppearance
                    ? NSColor.white.withAlphaComponent(0.35)
                    : NSColor.black.withAlphaComponent(0.22)).cgColor
        }
    }

    private func makeIconButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let btn = NSButton()
        btn.bezelStyle = .recessed
        btn.isBordered = false
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        btn.contentTintColor = toolbarIconColor
        btn.toolTip = tooltip
        btn.target = self
        btn.action = action
        btn.widthAnchor.constraint(equalToConstant: 26).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return btn
    }

    private func makeTextActionButton(title: String, symbol: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.bezelStyle = .recessed
        btn.isBordered = false
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        btn.imagePosition = .imageLeading
        btn.contentTintColor = toolbarIconColor
        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        btn.font = font
        btn.attributedTitle = NSAttributedString(
            string: title,
            attributes: [.font: font, .foregroundColor: toolbarIconColor]
        )
        btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return btn
    }

    private func makeSeparator() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = (isDarkAppearance
            ? NSColor.white.withAlphaComponent(0.20)
            : NSColor.black.withAlphaComponent(0.15)).cgColor
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 18).isActive = true
        return v
    }

    private func toolTag(_ tool: AnnotationTool) -> Int {
        AnnotationTool.allCases.firstIndex(of: tool) ?? 0
    }

    private func toggleOrSelectTool(_ tool: AnnotationTool) {
        applyToolSelection(currentTool == tool ? .none : tool)
    }

    private func applyToolSelection(_ tool: AnnotationTool) {
        currentTool = tool
        for (t, btn) in toolButtons {
            let isSelected = (t == currentTool)
            btn.contentTintColor = isSelected ? toolbarAccentColor : toolbarIconColor
            btn.layer?.backgroundColor = isSelected ? toolbarAccentColor.withAlphaComponent(0.20).cgColor : NSColor.clear.cgColor
        }
        window?.invalidateCursorRects(for: self)
        cursor(for: cursorPoint).set()
        showToolbar()
        needsDisplay = true
    }

    private func pushUndoSnapshot(_ snapshot: [AnnotationItem]) {
        undoStack.append(snapshot)
        redoStack.removeAll()
        refreshUndoRedoButtons()
    }

    private func refreshUndoRedoButtons() {
        undoButton?.isEnabled = !undoStack.isEmpty
        undoButton?.alphaValue = undoStack.isEmpty ? 0.35 : 1.0
        redoButton?.isEnabled = !redoStack.isEmpty
        redoButton?.alphaValue = redoStack.isEmpty ? 0.35 : 1.0
    }

    @objc private func selectTool(_ sender: NSButton) {
        commitActiveTextFieldIfNeeded()
        let idx = sender.tag
        guard idx >= 0 && idx < AnnotationTool.allCases.count else { return }
        toggleOrSelectTool(AnnotationTool.allCases[idx])
    }

    @objc private func selectSize(_ sender: NSButton) {
        guard sender.tag >= 0 && sender.tag < sizePresets.count else { return }
        currentLineWidth = sizePresets[sender.tag].lineWidth
        currentFontSize = sizePresets[sender.tag].fontSize
        if let idx = selectedAnnotationIndex, annotations.indices.contains(idx) {
            pushUndoSnapshot(annotations)
            annotations[idx].lineWidth = currentLineWidth
            annotations[idx].fontSize = currentFontSize
            needsDisplay = true
        }
        refreshSubToolbarAppearance()
    }

    @objc private func selectColor(_ sender: NSButton) {
        guard sender.tag >= 0 && sender.tag < paletteColors.count else { return }
        currentColor = paletteColors[sender.tag]
        if let idx = selectedAnnotationIndex, annotations.indices.contains(idx) {
            pushUndoSnapshot(annotations)
            annotations[idx].color = currentColor
            needsDisplay = true
        }
        refreshSubToolbarAppearance()
    }

    @objc private func undoAction() {
        commitActiveTextFieldIfNeeded()
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = prev
        selectedAnnotationIndex = nil
        nextStepNumber = (annotations.filter { $0.tool == .stepNumber }.map(\.stepNumber).max() ?? 0) + 1
        refreshUndoRedoButtons()
        needsDisplay = true
    }

    @objc private func redoAction() {
        commitActiveTextFieldIfNeeded()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selectedAnnotationIndex = nil
        nextStepNumber = (annotations.filter { $0.tool == .stepNumber }.map(\.stepNumber).max() ?? 0) + 1
        refreshUndoRedoButtons()
        needsDisplay = true
    }

    @objc private func copyClicked() { copyAndDismiss() }
    @objc private func saveClicked() { saveAndDismiss() }
    @objc private func pinClicked() { pinAndDismiss() }
    @objc private func ocrClicked() { performOCRAndDismiss() }
    @objc private func cancelClicked() { onDismiss() }

    // MARK: - Finalize Actions

    private func renderSelectedImage() -> CGImage? {
        commitActiveTextFieldIfNeeded()
        if mode == .editPin, let pinImg = pinBaseImage {
            let outW = pinImg.width
            let outH = pinImg.height
            let scaleX = selectionRect.width > 0 ? CGFloat(outW) / selectionRect.width : 1.0
            let scaleY = selectionRect.height > 0 ? CGFloat(outH) / selectionRect.height : 1.0
            return ImageHelpers.renderBitmap(width: outW, height: outH) { cg in
                cg.draw(pinImg, in: CGRect(x: 0, y: 0, width: outW, height: outH))
                cg.saveGState()
                cg.scaleBy(x: scaleX, y: scaleY)
                let localAnns = annotations.map { item -> AnnotationItem in
                    var copy = item
                    copy.translate(by: CGSize(width: -selectionRect.origin.x, height: -selectionRect.origin.y))
                    return copy
                }
                AnnotationRenderer.draw(annotations: localAnns, in: cg, baseCGImage: pinImg, viewSize: selectionRect.size)
                cg.restoreGState()
            } ?? pinImg
        }
        return AnnotationRenderer.renderFinalImage(
            baseCGImage: capture.cgImage,
            selectionRectInView: selectionRect,
            viewSize: bounds.size,
            annotations: annotations
        )
    }

    private func copyAndDismiss() {
        guard let img = renderSelectedImage() else { onDismiss(); return }
        ImageHelpers.copyToClipboard(img)
        if mode == .editPin, let onPinEdited {
            onPinEdited(img)
            onDismiss()
            return
        }
        onDismiss()
    }

    private func saveAndDismiss() {
        guard let img = renderSelectedImage() else { onDismiss(); return }
        onDismiss()
        ImageHelpers.saveWithPanel(img)
    }

    private func pinAndDismiss() {
        guard let img = renderSelectedImage() else { onDismiss(); return }
        if mode == .editPin, let onPinEdited {
            onPinEdited(img)
            onDismiss()
            return
        }
        let screenRect = CGRect(
            x: capture.screen.frame.origin.x + selectionRect.origin.x,
            y: capture.screen.frame.origin.y + selectionRect.origin.y,
            width: selectionRect.width,
            height: selectionRect.height
        )
        onDismiss()
        PinWindowManager.shared.pin(cgImage: img, initialScreenRect: screenRect)
    }

    private func performOCRAndDismiss() {
        guard let img = renderSelectedImage() else { onDismiss(); return }
        onDismiss()
        Task {
            let result = await OCREngine.recognize(cgImage: img)
            await MainActor.run {
                OCRResultWindow.show(result: result)
            }
        }
    }

    private func performLongScrollAndDismiss() {
        let globalRect = CGRect(
            x: capture.screen.frame.origin.x + selectionRect.origin.x,
            y: capture.screen.frame.origin.y + selectionRect.origin.y,
            width: selectionRect.width,
            height: selectionRect.height
        )
        let screen = capture.screen
        onDismiss()
        LongScreenshotController.shared.start(region: globalRect, on: screen)
    }

    // MARK: - Geometry Helpers

    private func clampToBounds(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: max(0, min(bounds.width, pt.x)), y: max(0, min(bounds.height, pt.y)))
    }

    private func handlePoints(for r: CGRect) -> [(DragHandle, CGPoint)] {
        [
            (.topLeft, CGPoint(x: r.minX, y: r.maxY)),
            (.top, CGPoint(x: r.midX, y: r.maxY)),
            (.topRight, CGPoint(x: r.maxX, y: r.maxY)),
            (.right, CGPoint(x: r.maxX, y: r.midY)),
            (.bottomRight, CGPoint(x: r.maxX, y: r.minY)),
            (.bottom, CGPoint(x: r.midX, y: r.minY)),
            (.bottomLeft, CGPoint(x: r.minX, y: r.minY)),
            (.left, CGPoint(x: r.minX, y: r.midY))
        ]
    }

    private func hitTestHandle(at pt: CGPoint) -> DragHandle {
        for (handle, hPt) in handlePoints(for: selectionRect) {
            if hypot(pt.x - hPt.x, pt.y - hPt.y) <= 10 {
                return handle
            }
        }
        return .none
    }

    private func updateSelection(with handle: DragHandle, to pt: CGPoint) {
        let dx = pt.x - dragStartPoint.x
        let dy = pt.y - dragStartPoint.y
        var r = dragStartRect

        switch handle {
        case .move:
            r.origin.x = max(0, min(bounds.width - r.width, r.origin.x + dx))
            r.origin.y = max(0, min(bounds.height - r.height, r.origin.y + dy))
        case .topLeft:
            let newMinX = min(dragStartRect.maxX - 10, pt.x)
            let newMaxY = max(dragStartRect.minY + 10, pt.y)
            r = CGRect(x: newMinX, y: dragStartRect.minY, width: dragStartRect.maxX - newMinX, height: newMaxY - dragStartRect.minY)
        case .top:
            let newMaxY = max(dragStartRect.minY + 10, pt.y)
            r.size.height = newMaxY - dragStartRect.minY
        case .topRight:
            let newMaxX = max(dragStartRect.minX + 10, pt.x)
            let newMaxY = max(dragStartRect.minY + 10, pt.y)
            r = CGRect(x: dragStartRect.minX, y: dragStartRect.minY, width: newMaxX - dragStartRect.minX, height: newMaxY - dragStartRect.minY)
        case .right:
            let newMaxX = max(dragStartRect.minX + 10, pt.x)
            r.size.width = newMaxX - dragStartRect.minX
        case .bottomRight:
            let newMaxX = max(dragStartRect.minX + 10, pt.x)
            let newMinY = min(dragStartRect.maxY - 10, pt.y)
            r = CGRect(x: dragStartRect.minX, y: newMinY, width: newMaxX - dragStartRect.minX, height: dragStartRect.maxY - newMinY)
        case .bottom:
            let newMinY = min(dragStartRect.maxY - 10, pt.y)
            r = CGRect(x: dragStartRect.minX, y: newMinY, width: dragStartRect.width, height: dragStartRect.maxY - newMinY)
        case .bottomLeft:
            let newMinX = min(dragStartRect.maxX - 10, pt.x)
            let newMinY = min(dragStartRect.maxY - 10, pt.y)
            r = CGRect(x: newMinX, y: newMinY, width: dragStartRect.maxX - newMinX, height: dragStartRect.maxY - newMinY)
        case .left:
            let newMinX = min(dragStartRect.maxX - 10, pt.x)
            r = CGRect(x: newMinX, y: dragStartRect.minY, width: dragStartRect.maxX - newMinX, height: dragStartRect.height)
        case .none:
            break
        }
        selectionRect = r
    }
}

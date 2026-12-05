import AppKit
import CoreGraphics
import CoreImage

enum AnnotationTool: CaseIterable, Equatable {
    case none
    case rect
    case circle
    case arrow
    case brush
    case text
    case stepNumber
    case mosaic
    case blur
}

enum AnnotationResizeHandle: CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
    case startPoint, endPoint
}

struct AnnotationItem {
    var tool: AnnotationTool
    var startPoint: CGPoint
    var endPoint: CGPoint
    var points: [CGPoint] = []
    var text: String = ""
    var stepNumber: Int = 1
    var color: NSColor = .systemRed
    var lineWidth: CGFloat = 3.0
    var fontSize: CGFloat = 18.0

    var normalizedRect: CGRect {
        CGRect(
            x: min(startPoint.x, endPoint.x),
            y: min(startPoint.y, endPoint.y),
            width: abs(endPoint.x - startPoint.x),
            height: abs(endPoint.y - startPoint.y)
        )
    }

    var boundingBox: CGRect {
        switch tool {
        case .none:
            return .zero
        case .rect, .circle, .mosaic, .blur:
            return normalizedRect
        case .arrow:
            return normalizedRect.insetBy(dx: -6, dy: -6)
        case .brush:
            guard let first = points.first else { return .zero }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points.dropFirst() {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: max(4, maxX - minX), height: max(4, maxY - minY))
                .insetBy(dx: -lineWidth * 0.5, dy: -lineWidth * 0.5)
        case .text:
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            ]
            let sz = (text.isEmpty ? "T" : text as NSString).size(withAttributes: attrs)
            return CGRect(origin: startPoint, size: CGSize(width: max(20, sz.width), height: max(18, sz.height)))
        case .stepNumber:
            let r = max(11.0, lineWidth * 2.5 + 7.0)
            return CGRect(x: startPoint.x - r, y: startPoint.y - r, width: r * 2, height: r * 2)
        }
    }

    func hitTest(_ pt: CGPoint, tolerance: CGFloat = 8.0) -> Bool {
        switch tool {
        case .none:
            return false
        case .rect:
            let outer = normalizedRect.insetBy(dx: -tolerance, dy: -tolerance)
            let inner = normalizedRect.insetBy(dx: tolerance, dy: tolerance)
            return outer.contains(pt) && (inner.isNull || !inner.contains(pt) || normalizedRect.width < tolerance * 3 || normalizedRect.height < tolerance * 3)
        case .circle:
            let r = normalizedRect
            let outer = r.insetBy(dx: -tolerance, dy: -tolerance)
            guard outer.contains(pt) else { return false }
            if r.width < tolerance * 3 || r.height < tolerance * 3 {
                return true
            }
            let rxOut = max(1, r.width * 0.5 + tolerance)
            let ryOut = max(1, r.height * 0.5 + tolerance)
            let rxIn = max(1, r.width * 0.5 - tolerance)
            let ryIn = max(1, r.height * 0.5 - tolerance)
            let dx = pt.x - r.midX
            let dy = pt.y - r.midY
            let inOuter = (dx * dx) / (rxOut * rxOut) + (dy * dy) / (ryOut * ryOut) <= 1.0
            let outsideInner = (dx * dx) / (rxIn * rxIn) + (dy * dy) / (ryIn * ryIn) >= 1.0
            return inOuter && outsideInner
        case .mosaic, .blur, .text, .stepNumber:
            return boundingBox.insetBy(dx: -4, dy: -4).contains(pt)
        case .arrow:
            return Self.distance(from: pt, toSegment: (startPoint, endPoint)) <= max(tolerance, lineWidth + 4)
        case .brush:
            guard !points.isEmpty else { return false }
            let thresh = max(tolerance, lineWidth * 0.5 + 5)
            if points.count == 1 {
                return hypot(pt.x - points[0].x, pt.y - points[0].y) <= thresh
            }
            for i in 0..<(points.count - 1) {
                if Self.distance(from: pt, toSegment: (points[i], points[i + 1])) <= thresh {
                    return true
                }
            }
            return false
        }
    }

    var cornerHandles: [(AnnotationResizeHandle, CGPoint)] {
        guard tool == .rect || tool == .circle || tool == .mosaic || tool == .blur || tool == .text else {
            return []
        }
        let box = boundingBox
        return [
            (.topLeft, CGPoint(x: box.minX, y: box.maxY)),
            (.topRight, CGPoint(x: box.maxX, y: box.maxY)),
            (.bottomLeft, CGPoint(x: box.minX, y: box.minY)),
            (.bottomRight, CGPoint(x: box.maxX, y: box.minY))
        ]
    }

    func hitTestHandle(_ pt: CGPoint, radius: CGFloat = 8.0) -> AnnotationResizeHandle? {
        if tool == .arrow {
            if hypot(pt.x - startPoint.x, pt.y - startPoint.y) <= radius { return .startPoint }
            if hypot(pt.x - endPoint.x, pt.y - endPoint.y) <= radius { return .endPoint }
            return nil
        }
        for (h, p) in cornerHandles where hypot(pt.x - p.x, pt.y - p.y) <= radius {
            return h
        }
        return nil
    }

    mutating func translate(by delta: CGSize) {
        startPoint.x += delta.width
        startPoint.y += delta.height
        endPoint.x += delta.width
        endPoint.y += delta.height
        for i in points.indices {
            points[i].x += delta.width
            points[i].y += delta.height
        }
    }

    mutating func resize(handle: AnnotationResizeHandle, to pt: CGPoint) {
        if tool == .arrow {
            if handle == .startPoint { startPoint = pt }
            else if handle == .endPoint { endPoint = pt }
            return
        }
        if tool == .text {
            let box = boundingBox
            let isBottom = (handle == .bottomLeft || handle == .bottomRight)
            let newH = isBottom ? max(12, box.maxY - pt.y) : max(12, pt.y - box.minY)
            let ratio = newH / max(1, box.height)
            fontSize = max(10, min(72, fontSize * ratio))
            if isBottom {
                startPoint.y = box.maxY - boundingBox.height
            }
            return
        }
        var r = normalizedRect
        switch handle {
        case .topLeft:
            let newW = max(6, r.maxX - pt.x)
            let newH = max(6, pt.y - r.minY)
            r = CGRect(x: r.maxX - newW, y: r.minY, width: newW, height: newH)
        case .topRight:
            r.size.width = max(6, pt.x - r.minX)
            r.size.height = max(6, pt.y - r.minY)
        case .bottomLeft:
            let newW = max(6, r.maxX - pt.x)
            let newH = max(6, r.maxY - pt.y)
            r = CGRect(x: r.maxX - newW, y: r.maxY - newH, width: newW, height: newH)
        case .bottomRight:
            let newH = max(6, r.maxY - pt.y)
            r = CGRect(x: r.minX, y: r.maxY - newH, width: max(6, pt.x - r.minX), height: newH)
        case .startPoint, .endPoint:
            break
        }
        startPoint = CGPoint(x: r.minX, y: r.minY)
        endPoint = CGPoint(x: r.maxX, y: r.maxY)
    }

    private static func distance(from p: CGPoint, toSegment seg: (CGPoint, CGPoint)) -> CGFloat {
        let (a, b) = seg
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq == 0 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

enum AnnotationRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Draws all annotations in AppKit view coordinates (origin bottom-left).
    /// `baseCGImage` is the full-screen CGImage; `viewSize` is the overlay view bounds size.
    static func draw(
        annotations: [AnnotationItem],
        in context: CGContext,
        baseCGImage: CGImage?,
        viewSize: CGSize
    ) {
        for item in annotations {
            drawSingle(item: item, in: context, baseCGImage: baseCGImage, viewSize: viewSize)
        }
    }

    static func drawSelectionBox(for item: AnnotationItem, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }

        let box = item.boundingBox.insetBy(dx: -4, dy: -4)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        context.setLineWidth(1.25)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(box)

        let handlePoints: [CGPoint]
        if item.tool == .arrow {
            handlePoints = [item.startPoint, item.endPoint]
        } else {
            handlePoints = item.cornerHandles.map(\.1)
        }

        context.setLineDash(phase: 0, lengths: [])
        for pt in handlePoints {
            let r = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
            context.setFillColor(NSColor.systemBlue.cgColor)
            context.fillEllipse(in: r)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1.2)
            context.strokeEllipse(in: r)
        }
    }

    static func drawSingle(
        item: AnnotationItem,
        in context: CGContext,
        baseCGImage: CGImage?,
        viewSize: CGSize
    ) {
        context.saveGState()
        defer { context.restoreGState() }

        switch item.tool {
        case .none:
            break

        case .rect:
            let rect = item.normalizedRect
            guard rect.width > 1, rect.height > 1 else { return }
            context.setStrokeColor(item.color.cgColor)
            context.setLineWidth(item.lineWidth)
            context.setLineJoin(.round)
            context.stroke(rect)

        case .circle:
            let rect = item.normalizedRect
            guard rect.width > 1, rect.height > 1 else { return }
            context.setStrokeColor(item.color.cgColor)
            context.setLineWidth(item.lineWidth)
            context.strokeEllipse(in: rect)

        case .arrow:
            drawArrow(from: item.startPoint, to: item.endPoint, color: item.color, lineWidth: item.lineWidth, in: context)

        case .brush:
            guard item.points.count >= 2 else { return }
            context.setStrokeColor(item.color.cgColor)
            context.setLineWidth(item.lineWidth)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.beginPath()
            context.move(to: item.points[0])
            for pt in item.points.dropFirst() {
                context.addLine(to: pt)
            }
            context.strokePath()

        case .text:
            guard !item.text.isEmpty else { return }
            let haloColor = (item.color == .black)
                ? NSColor.white.withAlphaComponent(0.75)
                : NSColor.black.withAlphaComponent(0.35)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: item.fontSize, weight: .semibold),
                .foregroundColor: item.color,
                .strokeColor: haloColor,
                .strokeWidth: -2.0
            ]
            let attrStr = NSAttributedString(string: item.text, attributes: attrs)
            attrStr.draw(at: item.startPoint)

        case .stepNumber:
            let radius: CGFloat = max(11.0, item.lineWidth * 2.5 + 7.0)
            let circleRect = CGRect(
                x: item.startPoint.x - radius,
                y: item.startPoint.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.setFillColor(item.color.cgColor)
            context.fillEllipse(in: circleRect)
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(1.5)
            context.strokeEllipse(in: circleRect)

            let numStr = "\(item.stepNumber)"
            let fontSize = radius * 1.15
            let numColor: NSColor = (item.color == .white || item.color == .systemYellow) ? .black : .white
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: numColor
            ]
            let sz = (numStr as NSString).size(withAttributes: attrs)
            let textPt = CGPoint(x: circleRect.midX - sz.width / 2, y: circleRect.midY - sz.height / 2)
            (numStr as NSString).draw(at: textPt, withAttributes: attrs)

        case .mosaic, .blur:
            let rect = item.normalizedRect
            guard rect.width > 2, rect.height > 2, let base = baseCGImage else { return }
            drawFilteredRegion(
                rect: rect,
                isMosaic: item.tool == .mosaic,
                in: context,
                baseCGImage: base,
                viewSize: viewSize
            )
        }
    }

    private static func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, lineWidth: CGFloat, in context: CGContext) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 4 else { return }

        let angle = atan2(dy, dx)
        let headLength = max(14.0, lineWidth * 4.5)
        let headAngle: CGFloat = .pi / 6.5

        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * (headLength * 0.65),
            y: end.y - sin(angle) * (headLength * 0.65)
        )

        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.beginPath()
        context.move(to: start)
        context.addLine(to: shaftEnd)
        context.strokePath()

        let p1 = CGPoint(
            x: end.x - headLength * cos(angle - headAngle),
            y: end.y - headLength * sin(angle - headAngle)
        )
        let p2 = CGPoint(
            x: end.x - headLength * cos(angle + headAngle),
            y: end.y - headLength * sin(angle + headAngle)
        )

        context.beginPath()
        context.move(to: end)
        context.addLine(to: p1)
        context.addLine(to: p2)
        context.closePath()
        context.fillPath()
    }

    private static func drawFilteredRegion(
        rect: CGRect,
        isMosaic: Bool,
        in context: CGContext,
        baseCGImage: CGImage,
        viewSize: CGSize
    ) {
        guard viewSize.width > 0, viewSize.height > 0 else { return }
        let clampedRect = rect.intersection(CGRect(origin: .zero, size: viewSize))
        guard !clampedRect.isNull, clampedRect.width > 1, clampedRect.height > 1 else { return }

        let scaleX = CGFloat(baseCGImage.width) / viewSize.width
        let scaleY = CGFloat(baseCGImage.height) / viewSize.height
        let filterScale = max(scaleX, scaleY)

        // Convert AppKit view rect (origin bottom-left) to CGImage pixel rect (origin top-left)
        let pixelRect = CGRect(
            x: max(0, clampedRect.origin.x * scaleX),
            y: max(0, (viewSize.height - clampedRect.maxY) * scaleY),
            width: min(CGFloat(baseCGImage.width) - max(0, clampedRect.origin.x * scaleX), clampedRect.width * scaleX),
            height: min(CGFloat(baseCGImage.height) - max(0, (viewSize.height - clampedRect.maxY) * scaleY), clampedRect.height * scaleY)
        ).integral

        guard pixelRect.width > 1, pixelRect.height > 1,
              let cropped = baseCGImage.cropping(to: pixelRect) else { return }

        let ciInput = CIImage(cgImage: cropped)
        let filtered: CIImage?

        if isMosaic {
            let filter = CIFilter(name: "CIPixellate")
            filter?.setValue(ciInput, forKey: kCIInputImageKey)
            filter?.setValue(max(12.0, 10.0 * filterScale), forKey: kCIInputScaleKey)
            filtered = filter?.outputImage?.cropped(to: ciInput.extent)
        } else {
            let filter = CIFilter(name: "CIGaussianBlur")
            filter?.setValue(ciInput.clampedToExtent(), forKey: kCIInputImageKey)
            filter?.setValue(14.0 * filterScale, forKey: kCIInputRadiusKey)
            filtered = filter?.outputImage?.cropped(to: ciInput.extent)
        }

        if let out = filtered, let outCG = ciContext.createCGImage(out, from: ciInput.extent) {
            context.draw(outCG, in: clampedRect)
        }
    }

    /// Renders the final cropped selection with all annotations baked in at native Retina resolution.
    static func renderFinalImage(
        baseCGImage: CGImage,
        selectionRectInView: CGRect,
        viewSize: CGSize,
        annotations: [AnnotationItem]
    ) -> CGImage? {
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let scaleX = CGFloat(baseCGImage.width) / viewSize.width
        let scaleY = CGFloat(baseCGImage.height) / viewSize.height

        let cropPixelRect = CGRect(
            x: max(0, selectionRectInView.origin.x * scaleX),
            y: max(0, (viewSize.height - selectionRectInView.maxY) * scaleY),
            width: max(1, selectionRectInView.width * scaleX),
            height: max(1, selectionRectInView.height * scaleY)
        ).integral

        guard let croppedBase = baseCGImage.cropping(to: cropPixelRect) else { return nil }
        let outWidth = croppedBase.width
        let outHeight = croppedBase.height

        return ImageHelpers.renderBitmap(width: outWidth, height: outHeight) { cg in
            // Draw base image into full bitmap
            cg.draw(croppedBase, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))

            // Transform coordinate space so annotations in view coordinates map cleanly to the cropped pixel space
            cg.saveGState()
            cg.scaleBy(x: scaleX, y: scaleY)
            cg.translateBy(x: -selectionRectInView.origin.x, y: -selectionRectInView.origin.y)
            draw(annotations: annotations, in: cg, baseCGImage: baseCGImage, viewSize: viewSize)
            cg.restoreGState()
        } ?? croppedBase
    }
}

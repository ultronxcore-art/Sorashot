import AppKit
import CoreGraphics

enum MagnifierDrawer {
    /// Draws a crisp pixel-grid magnifier loupe near `cursorPoint` (in AppKit view coordinates).
    static func drawMagnifier(
        in context: CGContext,
        cursorPoint: CGPoint,
        viewSize: CGSize,
        baseCGImage: CGImage,
        selectionSize: CGSize?
    ) -> String {
        let loupeSize: CGFloat = 128
        let pixelRadius = 8 // 17x17 pixel grid zoomed
        let gridCount = pixelRadius * 2 + 1

        // Position loupe offset from cursor, keeping inside view bounds
        let infoHeight: CGFloat = 44
        var origin = CGPoint(x: cursorPoint.x + 20, y: cursorPoint.y - loupeSize - 24)
        if origin.x + loupeSize + 8 > viewSize.width {
            origin.x = cursorPoint.x - loupeSize - 20
        }
        if origin.y < infoHeight + 8 {
            origin.y = cursorPoint.y + 24
        }
        origin.x = max(8, min(viewSize.width - loupeSize - 8, origin.x))
        origin.y = max(infoHeight + 6, min(viewSize.height - loupeSize - 6, origin.y))

        let scaleX = CGFloat(baseCGImage.width) / max(1, viewSize.width)
        let scaleY = CGFloat(baseCGImage.height) / max(1, viewSize.height)

        let centerPixelX = max(0, min(baseCGImage.width - 1, Int((cursorPoint.x * scaleX).rounded())))
        let centerPixelY = max(0, min(baseCGImage.height - 1, Int(((viewSize.height - cursorPoint.y) * scaleY).rounded())))

        let desiredRect = CGRect(
            x: centerPixelX - pixelRadius,
            y: centerPixelY - pixelRadius,
            width: gridCount,
            height: gridCount
        )
        let imageBounds = CGRect(x: 0, y: 0, width: baseCGImage.width, height: baseCGImage.height)
        let cropRect = desiredRect.intersection(imageBounds)

        let hexString = samplePixelHex(image: baseCGImage, x: centerPixelX, y: centerPixelY)

        context.saveGState()
        defer { context.restoreGState() }

        // Outer card background
        let cardRect = CGRect(x: origin.x, y: origin.y - infoHeight, width: loupeSize, height: loupeSize + infoHeight)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 10, cornerHeight: 10, transform: nil)

        context.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        context.setFillColor(NSColor(white: 0.10, alpha: 0.94).cgColor)
        context.addPath(cardPath)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)

        // Zoomed pixel area
        let zoomRect = CGRect(x: origin.x + 2, y: origin.y + 2, width: loupeSize - 4, height: loupeSize - 4)
        let zoomPath = CGPath(roundedRect: zoomRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        context.saveGState()
        context.addPath(zoomPath)
        context.clip()

        if !cropRect.isNull, let sub = baseCGImage.cropping(to: cropRect) {
            // Place cropped pixels into their exact grid slots so edge clamping never shifts the center pixel.
            let cellW = zoomRect.width / CGFloat(gridCount)
            let cellH = zoomRect.height / CGFloat(gridCount)
            let offsetLeft = cropRect.minX - desiredRect.minX
            let offsetBottom = desiredRect.maxY - cropRect.maxY
            let drawRect = CGRect(
                x: zoomRect.minX + offsetLeft * cellW,
                y: zoomRect.minY + offsetBottom * cellH,
                width: cropRect.width * cellW,
                height: cropRect.height * cellH
            )
            context.interpolationQuality = .none
            context.draw(sub, in: drawRect)
        }

        // Crosshair at center pixel
        let cellW = zoomRect.width / CGFloat(gridCount)
        let cellH = zoomRect.height / CGFloat(gridCount)
        let centerCell = CGRect(
            x: zoomRect.origin.x + CGFloat(pixelRadius) * cellW,
            y: zoomRect.origin.y + CGFloat(pixelRadius) * cellH,
            width: cellW,
            height: cellH
        )
        context.setStrokeColor(NSColor.systemCyan.cgColor)
        context.setLineWidth(1.2)
        context.stroke(centerCell)

        // Crosshair lines
        context.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.45).cgColor)
        context.setLineWidth(0.75)
        context.beginPath()
        context.move(to: CGPoint(x: zoomRect.minX, y: centerCell.midY))
        context.addLine(to: CGPoint(x: zoomRect.maxX, y: centerCell.midY))
        context.move(to: CGPoint(x: centerCell.midX, y: zoomRect.minY))
        context.addLine(to: CGPoint(x: centerCell.midX, y: zoomRect.maxY))
        context.strokePath()

        context.restoreGState()

        // Card border
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
        context.setLineWidth(1.0)
        context.addPath(cardPath)
        context.strokePath()

        // Info text (Hex + Size/Coords + Hint)
        let sizeText: String
        if let s = selectionSize, s.width > 1, s.height > 1 {
            sizeText = "\(Int(s.width)) × \(Int(s.height))"
        } else {
            sizeText = "(\(Int(cursorPoint.x)), \(Int(viewSize.height - cursorPoint.y)))"
        }

        let para = NSMutableParagraphStyle()
        para.alignment = .center

        let line1 = NSAttributedString(
            string: "\(sizeText)  \(hexString)",
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor.white,
                .paragraphStyle: para
            ]
        )
        line1.draw(in: CGRect(x: origin.x + 4, y: origin.y - 20, width: loupeSize - 8, height: 16))

        let line2 = NSAttributedString(
            string: L10n.copyColorHint,
            attributes: [
                .font: NSFont.systemFont(ofSize: 9.5, weight: .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(0.65),
                .paragraphStyle: para
            ]
        )
        line2.draw(in: CGRect(x: origin.x + 4, y: origin.y - 37, width: loupeSize - 8, height: 14))

        return hexString
    }

    private static func samplePixelHex(image: CGImage, x: Int, y: Int) -> String {
        let clampedX = max(0, min(image.width - 1, x))
        let clampedY = max(0, min(image.height - 1, y))
        guard let cropped = image.cropping(to: CGRect(x: clampedX, y: clampedY, width: 1, height: 1)) else {
            return "#000000"
        }
        var pixel: [UInt8] = [0, 0, 0, 255]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return "#000000"
        }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return String(format: "#%02X%02X%02X", pixel[0], pixel[1], pixel[2])
    }
}

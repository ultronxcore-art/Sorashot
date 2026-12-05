import AppKit
import CoreGraphics

let outputPath = CommandLine.arguments.dropFirst().first ?? "AppIcon.icns"
let previewPNGPath = CommandLine.arguments.dropFirst(2).first

func renderIconPNG(pixelSize: Int) -> Data {
    let size = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    // Scale drawing from 1024x1024 design space
    let scale = size / 1024.0
    cg.scaleBy(x: scale, y: scale)

    let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let iconRect = canvas.insetBy(dx: 78, dy: 78)
    let cornerRadius: CGFloat = 196
    let squircle = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Outer drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -20), blur: 40, color: NSColor.black.withAlphaComponent(0.36).cgColor)
    cg.setFillColor(NSColor(calibratedRed: 0.06, green: 0.11, blue: 0.24, alpha: 1.0).cgColor)
    cg.addPath(squircle)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // Sky-inspired ("Sora") rich atmospheric gradient: deep indigo -> cobalt -> vibrant sky cyan
    let bgColors = [
        NSColor(calibratedRed: 0.05, green: 0.09, blue: 0.22, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.09, green: 0.27, blue: 0.58, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.16, green: 0.62, blue: 0.94, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.44, green: 0.85, blue: 1.00, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.42, 0.78, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: iconRect.minX, y: iconRect.minY),
            end: CGPoint(x: iconRect.maxX, y: iconRect.maxY),
            options: []
        )
    }

    // Soft radial horizon glow in upper-right
    let glowColors = [
        NSColor(calibratedRed: 0.75, green: 0.95, blue: 1.0, alpha: 0.42).cgColor,
        NSColor(calibratedRed: 0.30, green: 0.75, blue: 1.0, alpha: 0.0).cgColor
    ] as CFArray
    if let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        let glowCenter = CGPoint(x: iconRect.maxX - 160, y: iconRect.maxY - 140)
        cg.drawRadialGradient(
            glowGrad,
            startCenter: glowCenter,
            startRadius: 10,
            endCenter: glowCenter,
            endRadius: 520,
            options: []
        )
    }

    // Subtle glass inner rim
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
    cg.setLineWidth(6)
    cg.addPath(squircle)
    cg.strokePath()

    let center = CGPoint(x: iconRect.midX, y: iconRect.midY)

    // Translucent frosted capture card inside the viewfinder
    let cardRect = iconRect.insetBy(dx: 175, dy: 175)
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 64, cornerHeight: 64, transform: nil)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    cg.setFillColor(NSColor.white.withAlphaComponent(0.14).cgColor)
    cg.addPath(cardPath)
    cg.fillPath()
    cg.restoreGState()

    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    cg.setLineWidth(4)
    cg.addPath(cardPath)
    cg.strokePath()

    // Crisp white corner viewfinder brackets
    let bRect = iconRect.insetBy(dx: 145, dy: 145)
    let arm: CGFloat = 115
    let bracketRadius: CGFloat = 28

    let brackets = CGMutablePath()
    // Top-left
    brackets.move(to: CGPoint(x: bRect.minX, y: bRect.maxY - arm))
    brackets.addLine(to: CGPoint(x: bRect.minX, y: bRect.maxY - bracketRadius))
    brackets.addQuadCurve(to: CGPoint(x: bRect.minX + bracketRadius, y: bRect.maxY), control: CGPoint(x: bRect.minX, y: bRect.maxY))
    brackets.addLine(to: CGPoint(x: bRect.minX + arm, y: bRect.maxY))

    // Top-right
    brackets.move(to: CGPoint(x: bRect.maxX - arm, y: bRect.maxY))
    brackets.addLine(to: CGPoint(x: bRect.maxX - bracketRadius, y: bRect.maxY))
    brackets.addQuadCurve(to: CGPoint(x: bRect.maxX, y: bRect.maxY - bracketRadius), control: CGPoint(x: bRect.maxX, y: bRect.maxY))
    brackets.addLine(to: CGPoint(x: bRect.maxX, y: bRect.maxY - arm))

    // Bottom-right
    brackets.move(to: CGPoint(x: bRect.maxX, y: bRect.minY + arm))
    brackets.addLine(to: CGPoint(x: bRect.maxX, y: bRect.minY + bracketRadius))
    brackets.addQuadCurve(to: CGPoint(x: bRect.maxX - bracketRadius, y: bRect.minY), control: CGPoint(x: bRect.maxX, y: bRect.minY))
    brackets.addLine(to: CGPoint(x: bRect.maxX - arm, y: bRect.minY))

    // Bottom-left
    brackets.move(to: CGPoint(x: bRect.minX + arm, y: bRect.minY))
    brackets.addLine(to: CGPoint(x: bRect.minX + bracketRadius, y: bRect.minY))
    brackets.addQuadCurve(to: CGPoint(x: bRect.minX, y: bRect.minY + bracketRadius), control: CGPoint(x: bRect.minX, y: bRect.minY))
    brackets.addLine(to: CGPoint(x: bRect.minX, y: bRect.minY + arm))

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    cg.setStrokeColor(NSColor.white.cgColor)
    cg.setLineWidth(38)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.addPath(brackets)
    cg.strokePath()
    cg.restoreGState()

    // Stylized 6-blade camera aperture / shutter ring in the center
    let outerLensRadius: CGFloat = 158
    let innerApertureRadius: CGFloat = 62

    // Outer white ring
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -6), blur: 16, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    cg.setStrokeColor(NSColor.white.cgColor)
    cg.setLineWidth(24)
    cg.strokeEllipse(in: CGRect(
        x: center.x - outerLensRadius,
        y: center.y - outerLensRadius,
        width: outerLensRadius * 2,
        height: outerLensRadius * 2
    ))
    cg.restoreGState()

    // Aperture blades clipped inside the outer ring
    cg.saveGState()
    let lensClip = CGPath(ellipseIn: CGRect(
        x: center.x - (outerLensRadius - 14),
        y: center.y - (outerLensRadius - 14),
        width: (outerLensRadius - 14) * 2,
        height: (outerLensRadius - 14) * 2
    ), transform: nil)
    cg.addPath(lensClip)
    cg.clip()

    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
    cg.setLineWidth(14)
    cg.setLineCap(.round)

    let bladeCount = 6
    for i in 0..<bladeCount {
        let angle = CGFloat(i) * (.pi * 2.0 / CGFloat(bladeCount))
        let tangentAngle = angle + .pi / 2.0
        let start = CGPoint(
            x: center.x + cos(angle) * innerApertureRadius,
            y: center.y + sin(angle) * innerApertureRadius
        )
        let end = CGPoint(
            x: start.x + cos(tangentAngle) * 165,
            y: start.y + sin(tangentAngle) * 165
        )
        cg.move(to: start)
        cg.addLine(to: end)
    }
    cg.strokePath()
    cg.restoreGState()

    // Luminous sky-cyan core dot + crisp specular sparkle
    let coreRadius: CGFloat = 34
    let coreRect = CGRect(
        x: center.x - coreRadius,
        y: center.y - coreRadius,
        width: coreRadius * 2,
        height: coreRadius * 2
    )
    cg.setFillColor(NSColor(calibratedRed: 0.45, green: 0.90, blue: 1.0, alpha: 1.0).cgColor)
    cg.fillEllipse(in: coreRect)

    let glintRect = CGRect(x: center.x - 12, y: center.y + 6, width: 14, height: 14)
    cg.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
    cg.fillEllipse(in: glintRect)

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])!
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

// Standard macOS ICNS PNG chunk types
let specs: [(String, Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

var chunks = Data()
var largestPNG: Data?
for (tag, px) in specs {
    let png = renderIconPNG(pixelSize: px)
    if px == 1024 { largestPNG = png }
    chunks.append(contentsOf: tag.utf8.prefix(4))
    appendUInt32BE(&chunks, UInt32(8 + png.count))
    chunks.append(png)
}

var icns = Data("icns".utf8)
appendUInt32BE(&icns, UInt32(8 + chunks.count))
icns.append(chunks)

try icns.write(to: URL(fileURLWithPath: outputPath))
print("Generated \(outputPath) (\(icns.count) bytes)")

if let previewPNGPath, let largestPNG {
    try largestPNG.write(to: URL(fileURLWithPath: previewPNGPath))
    print("Generated preview \(previewPNGPath)")
}

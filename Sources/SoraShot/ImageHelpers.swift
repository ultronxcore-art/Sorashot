import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum CaptureCursorStyle: String, CaseIterable {
    case macCrosshair
    case magnifier

    private static let defaultsKey = "SoraShotCaptureCursorStyle"

    static var `default`: CaptureCursorStyle {
        get {
            if let raw = UserDefaults.standard.string(forKey: defaultsKey),
               let style = CaptureCursorStyle(rawValue: raw) {
                return style
            }
            return .macCrosshair
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    var displayName: String {
        switch self {
        case .macCrosshair: return L10n.captureStyleMacOS
        case .magnifier: return L10n.captureStyleMagnifier
        }
    }
}

enum CaptureImageFormat: String, CaseIterable {
    case png
    case jpeg
    case tiff
    case gif
    case bmp
    case pdf

    private static let defaultsKey = "SoraShotDefaultSaveFormat"

    static var `default`: CaptureImageFormat {
        get {
            if let raw = UserDefaults.standard.string(forKey: defaultsKey),
               let format = CaptureImageFormat(rawValue: raw) {
                return format
            }
            return .png
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    var displayName: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .tiff: return "TIFF"
        case .gif: return "GIF"
        case .bmp: return "BMP"
        case .pdf: return "PDF"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .tiff: return "tiff"
        case .gif: return "gif"
        case .bmp: return "bmp"
        case .pdf: return "pdf"
        }
    }

    var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .tiff: return .tiff
        case .gif: return .gif
        case .bmp: return .bmp
        case .pdf: return .pdf
        }
    }

    static func from(fileExtension ext: String) -> CaptureImageFormat? {
        switch ext.lowercased() {
        case "png": return .png
        case "jpg", "jpeg": return .jpeg
        case "tif", "tiff": return .tiff
        case "gif": return .gif
        case "bmp": return .bmp
        case "pdf": return .pdf
        default: return nil
        }
    }
}

@MainActor
private final class SaveFormatAccessoryController: NSObject {
    weak var panel: NSSavePanel?
    var selectedFormat: CaptureImageFormat
    let containerView: NSView

    init(panel: NSSavePanel, initialFormat: CaptureImageFormat) {
        self.panel = panel
        self.selectedFormat = initialFormat

        let label = NSTextField(labelWithString: L10n.saveFormatLabel)
        label.font = .systemFont(ofSize: 13)

        let popup = NSPopUpButton()
        for format in CaptureImageFormat.allCases {
            popup.addItem(withTitle: "\(format.displayName) (.\(format.fileExtension))")
            popup.lastItem?.representedObject = format.rawValue
            if format == initialFormat {
                popup.select(popup.lastItem)
            }
        }

        let stack = NSStackView(views: [label, popup])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 38))
        wrapper.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor)
        ])
        self.containerView = wrapper

        super.init()
        popup.target = self
        popup.action = #selector(formatChanged(_:))
    }

    @objc private func formatChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let format = CaptureImageFormat(rawValue: raw) else {
            return
        }
        selectedFormat = format
        guard let panel else { return }
        panel.allowedContentTypes = [format.utType]

        let currentName = panel.nameFieldStringValue
        let url = URL(fileURLWithPath: currentName)
        let baseName: String
        if CaptureImageFormat.from(fileExtension: url.pathExtension) != nil {
            baseName = url.deletingPathExtension().lastPathComponent
        } else {
            baseName = currentName
        }
        panel.nameFieldStringValue = "\(baseName).\(format.fileExtension)"
    }
}

enum ImageHelpers {
    static func copyToClipboard(_ cgImage: CGImage) {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let pngData = rep.representation(using: .png, properties: [:]) {
            pb.setData(pngData, forType: .png)
        }
        if let tiffData = rep.tiffRepresentation {
            pb.setData(tiffData, forType: .tiff)
        }
    }

    static func encode(_ cgImage: CGImage, as format: CaptureImageFormat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        var properties: [CFString: Any] = [:]
        if format == .jpeg {
            properties[kCGImageDestinationLossyCompressionQuality] = 0.92
        }

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    @MainActor
    static func saveWithPanel(_ cgImage: CGImage) {
        let defaultFormat = CaptureImageFormat.default
        let panel = NSSavePanel()
        panel.allowedContentTypes = [defaultFormat.utType]
        panel.allowsOtherFileTypes = true
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        panel.nameFieldStringValue = "SoraShot_\(formatter.string(from: Date())).\(defaultFormat.fileExtension)"
        panel.canCreateDirectories = true

        let accessory = SaveFormatAccessoryController(panel: panel, initialFormat: defaultFormat)
        panel.accessoryView = accessory.containerView

        NSApp.activate(ignoringOtherApps: true)
        let response = withExtendedLifetime(accessory) {
            panel.runModal()
        }
        if response == .OK, let url = panel.url {
            let format = CaptureImageFormat.from(fileExtension: url.pathExtension) ?? accessory.selectedFormat
            if let data = encode(cgImage, as: format) {
                do {
                    try data.write(to: url)
                } catch {
                    NSSound.beep()
                    let alert = NSAlert(error: error)
                    alert.runModal()
                }
            }
        }
    }

    static func renderBitmap(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard width > 0, height > 0,
              let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
              ),
              let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        draw(nsCtx.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    static func imageFromClipboard() -> CGImage? {
        let pb = NSPasteboard.general
        if let image = NSImage(pasteboard: pb) {
            var rect = CGRect(origin: .zero, size: image.size)
            return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        }
        return nil
    }

    /// Creates a crisp 18x18 template icon for the macOS menu bar.
    static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Corner brackets (viewfinder)
            let path = NSBezierPath()
            path.lineWidth = 1.7
            path.lineCapStyle = .round
            path.lineJoinStyle = .round

            let m: CGFloat = 2.5
            let len: CGFloat = 4.2
            let r = rect.insetBy(dx: m, dy: m)

            // Top-left
            path.move(to: NSPoint(x: r.minX, y: r.maxY - len))
            path.line(to: NSPoint(x: r.minX, y: r.maxY))
            path.line(to: NSPoint(x: r.minX + len, y: r.maxY))

            // Top-right
            path.move(to: NSPoint(x: r.maxX - len, y: r.maxY))
            path.line(to: NSPoint(x: r.maxX, y: r.maxY))
            path.line(to: NSPoint(x: r.maxX, y: r.maxY - len))

            // Bottom-right
            path.move(to: NSPoint(x: r.maxX, y: r.minY + len))
            path.line(to: NSPoint(x: r.maxX, y: r.minY))
            path.line(to: NSPoint(x: r.maxX - len, y: r.minY))

            // Bottom-left
            path.move(to: NSPoint(x: r.minX + len, y: r.minY))
            path.line(to: NSPoint(x: r.minX, y: r.minY))
            path.line(to: NSPoint(x: r.minX, y: r.minY + len))

            path.stroke()

            // Inner dot / pin accent
            let dotRect = NSRect(x: rect.midX - 2.0, y: rect.midY - 2.0, width: 4.0, height: 4.0)
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

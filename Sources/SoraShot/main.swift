import AppKit
import Foundation

@main
struct SoraShotMain {
    static func main() {
        let args = CommandLine.arguments
        if args.count >= 2, args[1] == "--ocr-helper" {
            guard args.count >= 3, !args[2].isEmpty else {
                FileHandle.standardError.write(Data("Usage: SoraShot --ocr-helper <image-path>\n".utf8))
                Foundation.exit(1)
            }
            Foundation.exit(OCREngine.runHelper(imagePath: args[2]))
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

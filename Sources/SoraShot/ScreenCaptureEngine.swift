import AppKit
import CoreGraphics
import ScreenCaptureKit

struct DisplayCapture {
    let screen: NSScreen
    let displayID: CGDirectDisplayID
    let cgImage: CGImage
    let scaleFactor: CGFloat
}

struct WindowFrameInfo {
    let rect: CGRect
    let ownerPID: pid_t
}

enum ScreenCaptureEngine {
    @MainActor private static var didRequestSystemPrompt = false

    static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        CGRequestScreenCaptureAccess()
    }

    @MainActor
    static func ensureScreenRecordingPermission() -> Bool {
        if hasScreenRecordingPermission() {
            return true
        }
        if !didRequestSystemPrompt {
            didRequestSystemPrompt = true
            requestScreenRecordingPermission()
        } else {
            showPermissionAlert()
        }
        return false
    }

    @MainActor
    static func showPermissionAlert() {
        SettingsWindow.show {}
    }

    private static func makeDisplayCapture(
        for scDisplay: SCDisplay,
        screenSize: CGSize,
        scaleFactor: CGFloat
    ) -> (SCContentFilter, SCStreamConfiguration) {
        let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = Int(screenSize.width * scaleFactor)
        config.height = Int(screenSize.height * scaleFactor)
        config.showsCursor = false
        config.capturesAudio = false
        return (filter, config)
    }

    /// Captures all connected displays simultaneously at native Retina resolution using ScreenCaptureKit.
    static func captureAllDisplays() async throws -> [DisplayCapture] {
        let permitted = await MainActor.run { ensureScreenRecordingPermission() }
        guard permitted else {
            throw CancellationError()
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            await MainActor.run {
                showPermissionAlert()
            }
            throw error
        }

        let screens = NSScreen.screens
        var results: [DisplayCapture] = []

        for screen in screens {
            guard let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
                continue
            }

            let scale = screen.backingScaleFactor
            let (filter, config) = makeDisplayCapture(for: scDisplay, screenSize: screen.frame.size, scaleFactor: scale)

            do {
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                results.append(DisplayCapture(screen: screen, displayID: displayID, cgImage: image, scaleFactor: scale))
            } catch {
                await MainActor.run {
                    showPermissionAlert()
                }
                throw error
            }
        }

        return results
    }

    /// Returns on-screen normal window frames + owner PIDs in AppKit global screen coordinates (front-to-back order).
    static func onScreenWindowFrames() -> [WindowFrameInfo] {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let ourPID = ProcessInfo.processInfo.processIdentifier
        var frames: [WindowFrameInfo] = []
        for info in infoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            let pid = (info[kCGWindowOwnerPID as String] as? Int32) ?? 0
            if pid == ourPID { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let cgRect = CGRect(dictionaryRepresentation: boundsDict),
                  cgRect.width >= 20, cgRect.height >= 20 else {
                continue
            }
            let appKitRect = CGRect(
                x: cgRect.origin.x,
                y: primaryHeight - cgRect.origin.y - cgRect.height,
                width: cgRect.width,
                height: cgRect.height
            )
            frames.append(WindowFrameInfo(rect: appKitRect, ownerPID: pid))
        }
        return frames
    }

    /// Captures a specific screen-space rectangle (in AppKit global screen coordinates) on a given display.
    static func captureRegion(
        globalRect: CGRect,
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        scaleFactor: CGFloat
    ) async throws -> CGImage {
        let permitted = await MainActor.run { ensureScreenRecordingPermission() }
        guard permitted else {
            throw CancellationError()
        }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            await MainActor.run {
                showPermissionAlert()
            }
            throw error
        }

        guard let scDisplay = content.displays.first(where: { $0.displayID == displayID }) else {
            throw NSError(domain: "SoraShot", code: 404, userInfo: [NSLocalizedDescriptionKey: "SCDisplay not found"])
        }

        let (filter, config) = makeDisplayCapture(for: scDisplay, screenSize: screenFrame.size, scaleFactor: scaleFactor)
        let fullImage: CGImage
        do {
            fullImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            await MainActor.run {
                showPermissionAlert()
            }
            throw error
        }

        // Convert AppKit globalRect (origin bottom-left) to CGImage pixel rect (origin top-left)
        let localX = globalRect.origin.x - screenFrame.origin.x
        let localYFromBottom = globalRect.origin.y - screenFrame.origin.y
        let localYFromTop = screenFrame.height - (localYFromBottom + globalRect.height)

        let rawPixelRect = CGRect(
            x: localX * scaleFactor,
            y: localYFromTop * scaleFactor,
            width: globalRect.width * scaleFactor,
            height: globalRect.height * scaleFactor
        )
        let imageBounds = CGRect(x: 0, y: 0, width: fullImage.width, height: fullImage.height)
        let cropRect = rawPixelRect.intersection(imageBounds).integral

        guard !cropRect.isNull, cropRect.width >= 1, cropRect.height >= 1,
              let cropped = fullImage.cropping(to: cropRect) else {
            throw NSError(domain: "SoraShot", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to crop captured image"])
        }
        return cropped
    }
}

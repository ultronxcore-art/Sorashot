import AppKit
import ApplicationServices
import CoreGraphics

final class ElementDetector: @unchecked Sendable {
    static let shared = ElementDetector()

    private let queue = DispatchQueue(label: "com.sorashot.elements", qos: .userInteractive)
    private let lock = NSLock()
    private var newestToken: Int = 0
    private var appCache: [pid_t: AXUIElement] = [:]

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self.lock.lock()
            self.appCache.removeValue(forKey: app.processIdentifier)
            self.lock.unlock()
        }
    }

    @MainActor
    func findHierarchy(
        at localPoint: CGPoint,
        screenFrame: CGRect,
        ownerPID: pid_t,
        windowRect: CGRect?,
        completion: @escaping @MainActor @Sendable ([CGRect]) -> Void
    ) {
        guard AXIsProcessTrusted(), ownerPID > 0 else {
            var fallback: [CGRect] = []
            if let w = windowRect { fallback.append(w) }
            fallback.append(CGRect(origin: .zero, size: screenFrame.size))
            completion(fallback)
            return
        }

        let primaryHeight = NSScreen.screens.first?.frame.height ?? screenFrame.height
        let globalAppKit = CGPoint(
            x: screenFrame.origin.x + localPoint.x,
            y: screenFrame.origin.y + localPoint.y
        )
        let quartzPt = CGPoint(x: globalAppKit.x, y: primaryHeight - globalAppKit.y)

        lock.lock()
        newestToken += 1
        let token = newestToken
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let current = self.newestToken
            self.lock.unlock()
            guard token == current else { return }

            var rects = self.lookupQuartz(at: quartzPt, pid: ownerPID, primaryHeight: primaryHeight, screenFrame: screenFrame)
            if let win = windowRect {
                Self.appendUnique(win, to: &rects)
            }
            Self.appendUnique(CGRect(origin: .zero, size: screenFrame.size), to: &rects)
            rects.sort { ($0.width * $0.height) < ($1.width * $1.height) }

            Task { @MainActor in
                if self.isCurrentToken(token) {
                    completion(rects)
                }
            }
        }
    }

    private func isCurrentToken(_ token: Int) -> Bool {
        lock.lock()
        let current = newestToken
        lock.unlock()
        return token == current
    }

    private func axApp(for pid: pid_t) -> AXUIElement {
        lock.lock()
        if let cached = appCache[pid] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)

        lock.lock()
        appCache[pid] = app
        lock.unlock()
        return app
    }

    private func lookupQuartz(at quartzPt: CGPoint, pid: pid_t, primaryHeight: CGFloat, screenFrame: CGRect) -> [CGRect] {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(axApp(for: pid), Float(quartzPt.x), Float(quartzPt.y), &hit) == .success,
              var current = hit else {
            return []
        }

        var out: [CGRect] = []
        for _ in 0..<16 {
            if let rect = axLocalRect(of: current, primaryHeight: primaryHeight, screenFrame: screenFrame),
               rect.width >= 6, rect.height >= 6 {
                Self.appendUnique(rect, to: &out)
            }
            if axRole(of: current) == kAXWindowRole as String { break }
            var parentRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentRef) == .success,
                  let parent = parentRef,
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else {
                break
            }
            current = parent as! AXUIElement
            if axRole(of: current) == kAXApplicationRole as String { break }
        }
        return out
    }

    private func axRole(of element: AXUIElement) -> String? {
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &val) == .success else { return nil }
        return val as? String
    }

    private func axLocalRect(of element: AXUIElement, primaryHeight: CGFloat, screenFrame: CGRect) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz) else {
            return nil
        }

        let appKitY = primaryHeight - pt.y - sz.height
        let globalAppKit = CGRect(x: pt.x, y: appKitY, width: sz.width, height: sz.height)
        let clipped = globalAppKit.intersection(screenFrame)
        guard !clipped.isNull else { return nil }
        return CGRect(
            x: clipped.origin.x - screenFrame.origin.x,
            y: clipped.origin.y - screenFrame.origin.y,
            width: clipped.width,
            height: clipped.height
        )
    }

    private static func appendUnique(_ rect: CGRect, to list: inout [CGRect]) {
        if !list.contains(where: {
            abs($0.origin.x - rect.origin.x) < 2 &&
            abs($0.origin.y - rect.origin.y) < 2 &&
            abs($0.width - rect.width) < 2 &&
            abs($0.height - rect.height) < 2
        }) {
            list.append(rect)
        }
    }
}

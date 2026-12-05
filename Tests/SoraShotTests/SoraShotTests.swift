import Testing
import CoreGraphics
@testable import SoraShot

@Test func renderBitmapAndEncode() {
    let img = ImageHelpers.renderBitmap(width: 40, height: 24) { cg in
        cg.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.9, alpha: 1.0))
        cg.fill(CGRect(x: 0, y: 0, width: 40, height: 24))
    }
    #expect(img != nil)
    #expect(img?.width == 40)
    #expect(img?.height == 24)

    if let img {
        #expect(ImageHelpers.encode(img, as: .png) != nil)
        #expect(ImageHelpers.encode(img, as: .jpeg) != nil)
    }
}

@Test func quickSignatureDetectsSingleChannelChangeOnAlignedSize() {
    // 64x64 RGBA = 16384 bytes (divisible by 1024 and 4)
    let imgA = ImageHelpers.renderBitmap(width: 64, height: 64) { cg in
        cg.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.3, alpha: 1.0))
        cg.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    }!
    let imgB = ImageHelpers.renderBitmap(width: 64, height: 64) { cg in
        cg.setFillColor(CGColor(red: 0.1, green: 0.8, blue: 0.3, alpha: 1.0))
        cg.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    }!
    #expect(ImageStitcher.quickSignature(imgA) != ImageStitcher.quickSignature(imgB))
}

@Test func annotationHitTestAndResize() {
    var rect = AnnotationItem(
        tool: .rect,
        startPoint: CGPoint(x: 10, y: 10),
        endPoint: CGPoint(x: 110, y: 60)
    )
    #expect(rect.hitTest(CGPoint(x: 10, y: 30)))
    #expect(!rect.hitTest(CGPoint(x: 60, y: 35)))

    rect.resize(handle: .topRight, to: CGPoint(x: 150, y: 80))
    #expect(abs(rect.normalizedRect.width - 140) < 0.5)
    #expect(abs(rect.normalizedRect.height - 70) < 0.5)
}

@Test func stitchOverlappingFrames() {
    let makeFrame: (CGFloat) -> CGImage = { offset in
        ImageHelpers.renderBitmap(width: 120, height: 100) { cg in
            cg.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            cg.fill(CGRect(x: 0, y: 0, width: 120, height: 100))
            cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            cg.fill(CGRect(x: 20, y: 10 + offset, width: 80, height: 16))
            cg.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.2, alpha: 1))
            cg.fill(CGRect(x: 20, y: 50 + offset, width: 80, height: 16))
        }!
    }
    let f1 = makeFrame(0)
    let f2 = makeFrame(30)
    let stitched = ImageStitcher.stitch(frames: [f1, f2])
    #expect(stitched != nil)
    #expect((stitched?.height ?? 0) > 100)
}

@Test func updateVersionComparison() {
    #expect(UpdateChecker.isNewerVersion("v1.0.1", than: "1.0.0"))
    #expect(UpdateChecker.isNewerVersion("1.1.0", than: "1.0.9"))
    #expect(!UpdateChecker.isNewerVersion("1.0.0", than: "1.0.0"))
    #expect(!UpdateChecker.isNewerVersion("v1.0", than: "1.0.0"))
    #expect(!UpdateChecker.isNewerVersion("0.9.9", than: "1.0.0"))
}

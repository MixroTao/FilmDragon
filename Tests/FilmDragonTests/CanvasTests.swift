import AppKit
import XCTest
@testable import FilmDragon

final class TrackpadEvent:NSEvent {
    var point=CGPoint.zero
    var scroll:CGFloat=0
    var pinch:CGFloat=0
    var inverted=false
    var momentum=false
    override var locationInWindow:NSPoint { point }
    override var hasPreciseScrollingDeltas:Bool { true }
    override var scrollingDeltaY:CGFloat { scroll }
    override var isDirectionInvertedFromDevice:Bool { inverted }
    override var momentumPhase:NSEvent.Phase { momentum ? .changed:[] }
    override var magnification:CGFloat { pinch }
}

@MainActor
final class CanvasTests:XCTestCase {
    private func image() throws -> CGImage {
        let context=try XCTUnwrap(CGContext(data:nil,width:400,height:300,bitsPerComponent:8,bytesPerRow:0,
                                            space:CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        return try XCTUnwrap(context.makeImage())
    }

    func testGlobalZoomUsesBackingPixelsAndReturnsToFit() async throws {
        _=NSApplication.shared
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:220,height:166),
                            styleMask:.borderless,backing:.buffered,defer:false)
        let canvas=Canvas()
        window.contentView=canvas
        canvas.setImages(hdr:try image(),sdr:try image())
        canvas.layoutSubtreeIfNeeded()
        let fit=canvas.imageRect
        XCTAssertEqual(fit.size,CGSize(width:200,height:150))
        for scale in [1,2] {
            canvas.toggleZoom()
            canvas.layoutSubtreeIfNeeded()
            XCTAssertEqual(canvas.convertToBacking(canvas.imageRect).width,400*CGFloat(scale))
            XCTAssertEqual(canvas.convertToBacking(canvas.imageRect).height,300*CGFloat(scale))
        }
        canvas.toggleZoom()
        canvas.layoutSubtreeIfNeeded()
        XCTAssertEqual(canvas.zoom,.fit)
        XCTAssertEqual(canvas.imageRect,fit)
    }

    func testLoupeSamplesPointerAtTwoTimesAndReleasesProof() async throws {
        _=NSApplication.shared
        let canvas=Canvas(),hdr=try image(),sdr=try image()
        let lens=canvas.loupe
        canvas.frame.size=CGSize(width:420,height:316)
        canvas.setHover(CGPoint(x:120,y:68))
        XCTAssertTrue(lens.isHidden)
        canvas.setImages(hdr:hdr,sdr:sdr)
        canvas.layoutSubtreeIfNeeded()
        XCTAssertFalse(canvas.loupeEnabled)
        XCTAssertTrue(lens.isHidden)
        canvas.toggleLoupe()
        XCTAssertFalse(lens.isHidden)
        XCTAssertNil(lens.hitTest(CGPoint(x:120,y:68)))
        XCTAssertTrue(lens.hdr.contents as AnyObject? === hdr)
        XCTAssertTrue(lens.sdr.contents as AnyObject? === sdr)
        XCTAssertEqual(lens.hdr.contentsFormat,.RGBA16Float)
        XCTAssertEqual(lens.hdr.toneMapMode,.ifSupported)
        XCTAssertEqual(lens.sdr.toneMapMode,.never)
        XCTAssertEqual(lens.hdr.frame.size,CGSize(width:800,height:600))
        let center=try XCTUnwrap(lens.hdr.superlayer).bounds.midX
        // The fitted image begins at (10,8). The cursor samples (110,60).
        XCTAssertEqual(center-lens.hdr.frame.minX,220)
        XCTAssertEqual(center-lens.hdr.frame.minY,120)
        canvas.toggleLoupe()
        XCTAssertTrue(lens.isHidden)
        canvas.toggleLoupe()
        XCTAssertFalse(lens.isHidden)
        canvas.setHover(CGPoint(x:409,y:307))
        XCTAssertTrue(canvas.bounds.contains(lens.frame))
        XCTAssertEqual(center-lens.hdr.frame.minX,798)
        XCTAssertEqual(center-lens.hdr.frame.minY,598)
        let replacement=try image()
        canvas.setImages(hdr:replacement,sdr:sdr)
        XCTAssertTrue(lens.hdr.contents as AnyObject? === replacement)
        canvas.setHover(CGPoint(x:5,y:150))
        XCTAssertTrue(lens.isHidden)
        XCTAssertNil(lens.hdr.contents)
        canvas.setHover(CGPoint(x:110,y:110))
        canvas.clear()
        XCTAssertTrue(lens.isHidden)
        XCTAssertNil(lens.sdr.contents)
    }

    func testTrackpadChangesDiameterAndMagnificationIndependently() async throws {
        _=NSApplication.shared
        let canvas=Canvas()
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:620,height:466),
                            styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView=canvas
        canvas.setImages(hdr:try image(),sdr:try image())
        canvas.layoutSubtreeIfNeeded()
        canvas.toggleLoupe()
        let lens=canvas.loupe,event=TrackpadEvent()
        event.point=canvas.convert(CGPoint(x:310,y:233),to:nil)
        event.scroll=100
        canvas.scrollWheel(with:event)
        XCTAssertEqual(lens.frame.width,200)
        XCTAssertEqual(lens.frame.height,200)
        XCTAssertEqual(lens.magnification,2)
        event.momentum=true
        canvas.scrollWheel(with:event)
        XCTAssertEqual(lens.diameter,200)
        event.momentum=false
        event.inverted=true
        canvas.scrollWheel(with:event)
        XCTAssertEqual(lens.diameter,184)
        event.pinch=0.1
        canvas.magnify(with:event)
        XCTAssertEqual(lens.magnification,2.113,accuracy:0.001)
        XCTAssertEqual(lens.frame.width,184)
        for (value,expected) in [(10.0,4.0),(-10.0,1.0)] {
            event.pinch=value
            canvas.magnify(with:event)
            XCTAssertEqual(lens.magnification,expected)
            XCTAssertEqual(lens.hdr.frame.width,canvas.imageRect.width*expected)
        }
        event.scroll=10000
        canvas.scrollWheel(with:event)
        XCTAssertEqual(lens.frame.width,100)
        event.scroll = -10000
        canvas.scrollWheel(with:event)
        XCTAssertEqual(lens.frame.width,420)
        XCTAssertEqual(canvas.zoom,.fit)
        canvas.toggleLoupe()
        canvas.toggleLoupe()
        XCTAssertEqual(lens.magnification,1)
        XCTAssertEqual(lens.frame.width,420)
    }

    func testLoupeTracksSDRComparisonAndZoom() async throws {
        _=NSApplication.shared
        let canvas=Canvas()
        let lens=canvas.loupe
        canvas.frame.size=CGSize(width:420,height:316)
        canvas.setImages(hdr:try image(),sdr:try image())
        canvas.toggleLoupe()
        canvas.mode=1
        canvas.layoutSubtreeIfNeeded()
        canvas.setHover(CGPoint(x:170,y:158))
        XCTAssertTrue(lens.hdr.isHidden)
        XCTAssertFalse(lens.sdr.isHidden)
        canvas.mode=2
        canvas.layoutSubtreeIfNeeded()
        XCTAssertFalse(lens.hdr.isHidden || lens.sdr.isHidden)
        XCTAssertEqual(lens.hdr.mask?.frame.width,400)
        for x in stride(from:180,through:240,by:1) {
            canvas.setHover(CGPoint(x:x,y:158))
            XCTAssertFalse(lens.isHidden)
            let wipe=try XCTUnwrap(lens.hdr.mask)
            XCTAssertEqual(lens.hdr.frame.minX+wipe.frame.width,84+CGFloat(210-x)*2)
        }
        canvas.toggleZoom()
        canvas.toggleZoom()
        canvas.mode=0
        canvas.layoutSubtreeIfNeeded()
        XCTAssertFalse(lens.isHidden || lens.hdr.isHidden)
        XCTAssertTrue(lens.sdr.isHidden)
        XCTAssertNil(lens.hdr.mask)
        XCTAssertEqual(lens.hdr.frame.width,1600)
        canvas.endHover()
        XCTAssertTrue(lens.isHidden)
    }
}

import AppKit
import XCTest
import FilmCore
@testable import FilmDragon

@MainActor
final class HeaderTests:XCTestCase {
    func testLoupeIconHasTwoHollowRings() async throws {
        _=NSApplication.shared
        let image=loupeIcon()
        XCTAssertEqual(image.size,NSSize(width:12,height:12))
        let bitmap=try XCTUnwrap(NSBitmapImageRep(data:try XCTUnwrap(image.tiffRepresentation)))
        let y=bitmap.pixelsHigh/2
        let row=(0..<bitmap.pixelsWide).map { (bitmap.colorAt(x:$0,y:y)?.alphaComponent ?? 0)>0.5 }
        XCTAssertFalse(row[bitmap.pixelsWide/2])
        XCTAssertEqual(row.split(separator:false).count,4)
    }

    func testLoupeShortcutAndButtonsAreIndependentOfGlobalZoom() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer { studio.pending?.cancel(); studio.screenTimer?.invalidate(); studio.window.close() }
        studio.shots=[Shot(URL(fileURLWithPath:"/tmp/Preview.dng"),studio.defaults)]
        studio.refreshSelection()
        studio.pending?.cancel()
        func pressZ(repeating:Bool=false) throws {
            let z=try XCTUnwrap(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
                timestamp:0,windowNumber:studio.window.windowNumber,context:nil,
                characters:"z",charactersIgnoringModifiers:"z",isARepeat:repeating,keyCode:6))
            studio.window.sendEvent(z)
        }
        for mode in [0,1] {
            let picker=studio.inspector.modes
            picker.selectedSegment=mode
            XCTAssertTrue(picker.sendAction(picker.action,to:picker.target))
            studio.arrange()
            XCTAssertFalse(studio.zoomButton.isHidden || studio.loupeButton.isHidden)
            XCTAssertLessThan(studio.zoomButton.frame.maxX,studio.loupeButton.frame.minX)
            XCTAssertEqual(studio.loupeButton.frame.midX-studio.zoomButton.frame.midX,25)
            XCTAssertFalse(studio.loupeButton.selected)
            try pressZ()
            try pressZ(repeating:true)
            XCTAssertTrue(studio.loupeButton.selected && studio.canvas.loupeEnabled)
            studio.loupeButton.performClick(nil)
            XCTAssertFalse(studio.loupeButton.selected || studio.canvas.loupeEnabled)
            XCTAssertEqual(studio.canvas.zoom,.fit)
        }
    }

    func testPreviewStatusFollowsModeWithoutRenderingAgain() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer { studio.screenTimer?.invalidate(); studio.window.close() }
        studio.proofHeadroom=4.93
        studio.refreshScreen()
        var recipe=studio.defaults
        studio.setPreviewStatus(recipe,width:3072,height:2048)
        let picker=studio.inspector.modes
        let ticket=studio.ticket
        for index in [0,1,0] {
            picker.selectedSegment=index
            XCTAssertTrue(picker.sendAction(picker.action,to:picker.target))
            XCTAssertEqual(studio.screen.isHidden,index==0)
            XCTAssertEqual(studio.screen.stringValue.isEmpty,index==0)
            XCTAssertEqual(studio.detail.toolTip,studio.detail.stringValue)
            if index==0 {
                XCTAssertEqual(studio.detail.stringValue,"Apple HDR HEIC    ·    3072 × 2048")
            } else {
                XCTAssertTrue(studio.detail.stringValue.contains("RAW · BT.2100 OOTF"))
                XCTAssertTrue(studio.detail.stringValue.contains("203 nit"))
            }
            XCTAssertEqual(studio.ticket,ticket)
        }
        recipe.output.delivery = .ultraJPEG
        recipe.film.enabled=true
        studio.setPreviewStatus(recipe,width:1365,height:2048)
        XCTAssertEqual(studio.detail.stringValue,recipe.output.delivery.rawValue+"    ·    1365 × 2048")
        studio.refreshSelection()
        XCTAssertTrue(studio.detail.stringValue.isEmpty)
    }

    func testBasicControlSizingAndStableHeaderHeight() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer { studio.screenTimer?.invalidate(); studio.window.close() }
        let picker=studio.inspector.modes
        let basicHeight=studio.header.frame.height
        let headerControls=[studio.mode,picker]
        XCTAssertTrue(headerControls.allSatisfy { $0.controlSize == .small })
        for index in [1,0] {
            picker.selectedSegment=index
            XCTAssertTrue(picker.sendAction(picker.action,to:picker.target))
            studio.arrange()
            XCTAssertEqual(studio.header.frame.height,basicHeight)
            XCTAssertTrue(headerControls.allSatisfy { $0.controlSize == .small })
            XCTAssertEqual(studio.exportButton.frame.height,30)
            XCTAssertLessThan(studio.reveal.frame.maxX,studio.exportButton.frame.minX)
        }
    }

    func testTitleLayout() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer { studio.screenTimer?.invalidate(); studio.window.close() }
        let title=studio.caption
        title.show(URL(fileURLWithPath:"Sample.DNG"),"Camera  ·  6016 × 4012")
        studio.window.displayIfNeeded()
        let zoom=try XCTUnwrap(studio.window.standardWindowButton(.zoomButton))
        let button=studio.root.convert(zoom.bounds,from:zoom)
        for full in [false,true,false] {
            let height=studio.arrangeHeader(width:960,fullscreen:full)
            XCTAssertLessThan(height,44)
            if full { XCTAssertEqual(studio.mark.frame.minX,10) }
            else {
                XCTAssertGreaterThan(studio.mark.frame.minX,button.maxX)
                XCTAssertEqual(studio.mark.frame.midY,button.midY,accuracy:0.5)
            }
            XCTAssertEqual(studio.inspector.modes.frame.maxX,948)
            XCTAssertFalse(studio.header.subviews.contains { $0.toolTip==L("Export log") })
            for item in [title,studio.title,studio.mode,studio.inspector.modes] as [NSView] {
                XCTAssertEqual(item.frame.midY,studio.mark.frame.midY,accuracy:0.5)
            }
            XCTAssertGreaterThan(title.frame.minX,studio.title.frame.maxX)
            XCTAssertLessThan(title.frame.maxX,studio.mode.frame.minX)
            XCTAssertGreaterThan(studio.inspector.modes.frame.minX,studio.mode.frame.maxX)
            XCTAssertEqual(title.text.stringValue,"Sample.DNG    Camera  ·  6016 × 4012")
            XCTAssertTrue(title.bounds.contains(title.text.frame))
            XCTAssertEqual(title.text.lineBreakMode,.byClipping)
            XCTAssertNil(title.timer)
        }
    }

    func testOverflowAndReset() async throws {
        _=NSApplication.shared
        let title=PhotoTitle()
        title.frame=NSRect(x:0,y:0,width:250,height:32)
        title.fit(center:125)
        let source=URL(fileURLWithPath:"A-long-camera-filename.dng")
        let metadata="Camera  ·  6016 × 4012"
        title.show(source,metadata)
        let clock=try XCTUnwrap(title.timer)
        XCTAssertEqual(clock.timeInterval,5)
        XCTAssertEqual(title.text.stringValue,source.lastPathComponent)
        clock.fire()
        XCTAssertEqual(title.text.stringValue,metadata)
        title.show(source,metadata)
        XCTAssertTrue(title.timer===clock)
        clock.fire()
        XCTAssertEqual(title.text.stringValue,source.lastPathComponent)
        title.frame.size.width=600
        title.fit(center:300)
        XCTAssertNil(title.timer)
        XCTAssertFalse(clock.isValid)
        XCTAssertTrue(title.text.stringValue.contains(metadata))

        let long=String(repeating:"测试🎞️",count:25)+".DNG"
        title.show(URL(fileURLWithPath:long),metadata)
        var joined=""
        for _ in 0..<12 where title.text.stringValue != metadata {
            XCTAssertTrue(title.bounds.contains(title.text.frame))
            joined+=title.text.stringValue
            title.timer?.fire()
        }
        XCTAssertEqual(joined,long)
        title.show(nil,"")
        XCTAssertNil(title.timer)
        XCTAssertTrue(title.text.stringValue.isEmpty)
    }
}

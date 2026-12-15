import XCTest
import AppKit
@testable import FilmCore
@testable import FilmDragon

@MainActor
final class InspectorTests: XCTestCase {
    private func views(_ view:NSView) -> [NSView] {
        [view]+view.subviews.flatMap { views($0) }
    }

    func testPreviewExposure() async throws {
        _=NSApplication.shared
        let inspector=Inspector()
        var recipe=Recipe()
        inspector.changed={ recipe=$0 }
        var camera=CameraInfo(width:6000,height:4000,temperature:5500,tint:0,baseline:1.75,
                              previewEV:1.24,camera:"Test",recoverySupported:true)
        inspector.display(recipe,camera)
        func flip(_ on:Bool) throws {
            let control=try XCTUnwrap(views(inspector).compactMap { $0 as? Switch }
                .first { $0.accessibilityLabel()==L("Match preview exposure") })
            control.state=on ? .on:.off
            XCTAssertTrue(control.sendAction(control.action,to:control.target))
            XCTAssertEqual(recipe.develop.useBaseline,on)
            XCTAssertEqual(recipe.develop.matchPreview,on)
            XCTAssertTrue(recipe.develop.recoverHighlights)
            XCTAssertEqual(recipe.develop.ev,0)
        }
        XCTAssertTrue(views(inspector).contains { ($0 as? NSTextField)?.stringValue=="+2.99 EV" })
        try flip(false)
        camera.previewEV=nil
        inspector.display(recipe,camera)
        try flip(true)
        XCTAssertTrue(views(inspector).contains { ($0 as? NSTextField)?.stringValue=="+1.75 EV" })
    }

    func testControlsAndFormatDefaults() async throws {
        _=NSApplication.shared
        let inspector=Inspector()
        var r=Recipe()
        r.film.enabled=true
        r.output.delivery = .appleJPEG
        r.output.quality=73
        inspector.changed={ r=$0 }
        inspector.display(r,nil)
        func select(_ format:Delivery) throws {
            let popup=try XCTUnwrap(views(inspector).compactMap { $0 as? Popup }
                .first { $0.accessibilityLabel()==L("File format") })
            popup.selectItem(withTitle:format.rawValue)
            XCTAssertTrue(popup.sendAction(popup.action,to:popup.target))
            XCTAssertEqual(r.output.delivery,format)
        }
        try select(.appleHEIC)
        let visible=Set(views(inspector).compactMap { $0.accessibilityLabel() })
            .union(views(inspector).compactMap { ($0 as? NSButton)?.title })
            .union(views(inspector).compactMap { ($0 as? NSTextField)?.stringValue })
        for name in ["ADX10 output","Balance neutral gray","Film MTF","Reflection radius","Particle area",
                     "HEIC quality","JPEG quality","HDR peak","SDR tone map","Advanced output","Parallel jobs"] {
            XCTAssertFalse(visible.contains(L(name)),name)
        }
        XCTAssertTrue(r.film.fullACES && r.film.neutralBalance && r.film.texture.mtf)
        XCTAssertEqual(r.output.quality,95)
        XCTAssertEqual(r.output.peak,1000)
        XCTAssertEqual(r.output.tone,.rcm)
        XCTAssertEqual(r.output.parallel,4)
        try select(.ultraJPEG)
        XCTAssertEqual(r.output.quality,73)
    }
}

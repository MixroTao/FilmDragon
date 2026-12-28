import AppKit
import XCTest
@testable import FilmCore
@testable import FilmDragon

@MainActor
final class SelectionTests:XCTestCase {
    func testFilmstripHasOnlyImportAndRemoveButtons() async throws {
        _=NSApplication.shared
        var imported=false,removed=false
        let strip=Filmstrip(plus:{ imported=true },minus:{ removed=true })
        strip.frame.size=NSSize(width:650,height:68)
        strip.layoutSubtreeIfNeeded()
        let buttons=strip.subviews.compactMap { $0 as? Button }
        XCTAssertEqual(buttons.map(\.toolTip),[L("Import RAW"),L("Remove selected")])
        for button in buttons { button.performClick(nil) }
        XCTAssertTrue(imported && removed)
        let scroll=try XCTUnwrap(strip.subviews.first { $0 is NSScrollView })
        XCTAssertEqual(scroll.frame.maxX,strip.bounds.maxX-8)
    }

    func testSelectionIsTheExportQueue() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer {
            studio.pending?.cancel()
            studio.screenTimer?.invalidate()
            studio.window.close()
        }
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        studio.shots=["A.dng","B.nef","C.cr3","D.arw"].map {
            Shot(dir.appendingPathComponent($0),studio.defaults)
        }
        func queue() -> [String] { studio.exportJobs().map { $0.source.lastPathComponent } }
        func pick(_ index:Int) throws {
            let thumb=try XCTUnwrap(views(studio.filmstrip).compactMap { $0 as? Thumb }
                .first { $0.shot === studio.shots[index] })
            let center=thumb.convert(NSPoint(x:11,y:11),to:thumb.superview)
            XCTAssertTrue(thumb.hitTest(center) === thumb.pick)
            thumb.pick.performClick(nil)
        }
        studio.select(0,[])
        XCTAssertEqual(queue(),["A.dng"])
        try pick(2)
        XCTAssertEqual(queue(),["A.dng","C.cr3"])
        XCTAssertEqual(studio.exportJobs(currentOnly:true).map { $0.source.lastPathComponent },["C.cr3"])
        try pick(0)
        XCTAssertEqual(queue(),["C.cr3"])
        try pick(2)
        XCTAssertTrue(queue().isEmpty && studio.exportJobs(currentOnly:true).isEmpty)
        XCTAssertFalse(studio.exportButton.isEnabled)
        studio.export()
        XCTAssertNil(studio.batch)
        studio.select(1,[])
        studio.select(3,.shift)
        XCTAssertEqual(queue(),["B.nef","C.cr3","D.arw"])
        studio.select(2,.shift)
        XCTAssertEqual(queue(),["B.nef","C.cr3"])
        studio.select(3,.command)
        XCTAssertEqual(queue(),["B.nef","C.cr3","D.arw"])
        XCTAssertTrue(studio.canvas.tryToPerform(#selector(NSResponder.selectAll(_:)),with:nil))
        XCTAssertEqual(queue().count,4)
        studio.select(3,[])
        XCTAssertEqual(queue(),["D.arw"])
        XCTAssertEqual(studio.exportButton.title,fmt("Export selected (%d)",1))
    }

    func testCopyActiveGradeAndPasteIntoSelection() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer {
            studio.pending?.cancel()
            studio.screenTimer?.invalidate()
            studio.window.close()
        }
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        studio.shots=["A.dng","B.nef","C.cr3","D.arw"].map {
            Shot(dir.appendingPathComponent($0),studio.defaults)
        }
        let a=studio.shots[0]
        a.develop.decoderVersion="8"
        a.develop.temperature=4290
        a.develop.tint = -16
        a.develop.ev=1.2
        a.develop.highlightEV = -1.65
        a.develop.midGrayEV=0.35
        a.develop.shadowEV=1.1
        a.develop.matchPreview=false
        a.film.enabled=true
        a.film.stockID="kodak_vision3_50d"
        a.film.texture.grainStrength=1.25
        a.film.texture.formatMM=12.42
        a.film.neutralBalance=false
        let source=a.recipe(studio.defaults.output)
        studio.select(0,[])
        XCTAssertFalse(studio.canPasteGrade)
        XCTAssertTrue(studio.canvas.tryToPerform(NSSelectorFromString("copy:"),with:nil))
        a.develop.ev=0
        a.film.enabled=false
        studio.defaults.output.longEdge=2048
        studio.select(1,[])
        studio.select(3,.command)
        XCTAssertTrue(studio.canPasteGrade)
        XCTAssertTrue(studio.canvas.tryToPerform(NSSelectorFromString("paste:"),with:nil))
        for i in [1,3] {
            XCTAssertEqual(studio.shots[i].develop,source.develop)
            XCTAssertEqual(studio.shots[i].film,source.film)
        }
        XCTAssertEqual(studio.shots[2].develop,Develop())
        XCTAssertFalse(studio.shots[2].film.enabled)
        XCTAssertFalse(a.film.enabled)
        XCTAssertEqual(studio.recipe.output.longEdge,2048)
        XCTAssertEqual(studio.selection,[1,3])
        XCTAssertEqual(studio.exportJobs().count,2)
        XCTAssertTrue(studio.exportJobs().allSatisfy { $0.recipe.develop.decoderVersion=="8" })
        XCTAssertTrue(studio.outputName.stringValue.contains("Vision3-50D"))
    }

    private func views(_ v:NSView) -> [NSView] { [v]+v.subviews.flatMap { views($0) } }
}

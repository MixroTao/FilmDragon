import AppKit
import XCTest
@testable import FilmCore
@testable import FilmDragon

@MainActor
final class SelectionTests:XCTestCase {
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

    private func views(_ v:NSView) -> [NSView] { [v]+v.subviews.flatMap { views($0) } }
}

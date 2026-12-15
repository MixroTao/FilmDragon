import AppKit
import XCTest
import FilmCore
@testable import FilmDragon

@MainActor
final class HeaderTests:XCTestCase {
    func testTitleLayout() async throws {
        _=NSApplication.shared
        let studio=Studio(engine:try Renderer())
        defer { studio.screenTimer?.invalidate(); studio.window.close() }
        studio.file.stringValue=String(repeating:"Image",count:16)+".DNG"
        studio.metadata.stringValue="Camera  ·  6016 × 4012"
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
            for item in [studio.file,studio.metadata,studio.title,studio.mode,studio.logs] as [NSView] {
                XCTAssertEqual(item.frame.midY,studio.mark.frame.midY,accuracy:0.5)
            }
            XCTAssertGreaterThan(studio.file.frame.minX,studio.title.frame.maxX)
            XCTAssertGreaterThan(studio.metadata.frame.minX,studio.file.frame.maxX)
            XCTAssertLessThan(studio.metadata.frame.maxX,studio.mode.frame.minX)
        }
    }
}

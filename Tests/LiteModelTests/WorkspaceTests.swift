import XCTest
import FilmCore
@testable import LiteModel

final class WorkspaceTests: XCTestCase {
    func testFilmAssets() throws {
        XCTAssertTrue(Stock.menuOrder.contains { $0.id == Film().stockID })
        for file in ["Stocks.json","Emulsions.json","Spectral.rgb16f","ACES2-1000.rgb16f"] {
            XCTAssertGreaterThan(try Data(contentsOf: Assets.directory.appendingPathComponent(file)).count, 0)
        }
    }

    func testResizeDuringEdit() {
        for (w,h) in [(466,678),(626,890),(890,626),(669,951),(951,669),(678,466),(390,844),(375,667),(320,568),(844,390),(310,620)] {
            let safe = CGRect(x: 13, y: 47, width: w-25, height: h-73)
            let p = PocketLayout(safe: safe, regular: min(w,h) >= 626)
            XCTAssertEqual(p.sidebar, w >= 626)
            XCTAssertTrue([p.canvas,p.strip,p.tools].allSatisfy { safe.contains($0) })
            XCTAssertFalse(p.canvas.intersects(p.strip))
            XCTAssertFalse(p.tools.intersects(p.strip.union(p.canvas)))
            XCTAssertGreaterThanOrEqual(p.canvas.height, 184)
            XCTAssertGreaterThanOrEqual(p.tools.width, 268)
            XCTAssertEqual(PocketLayout(safe: safe, regular: false, immersive: true).canvas, safe)
        }
    }

    func testSelectionAndPresetIsolation() {
        var s = PocketSession()
        let urls = ["a","b","c"].map { URL(fileURLWithPath: $0+".DNG") }
        s.add(urls)
        XCTAssertEqual(s.jobs.map(\.0), [urls[0]])
        XCTAssertEqual(s.recipe.output.delivery, .appleHEIC)
        XCTAssertEqual(s.recipe.output.longEdge, 3072)
        s.edit { $0.develop.ev = 1.25; $0.film.enabled = true; $0.film.texture.formatMM = 24.9 }
        s.copyGrade()
        s.select(1)
        s.select(2, multiple: true)
        s.edit { $0.output.delivery = .ultraJPEG; $0.output.mono = true }
        s.pasteGrade()
        XCTAssertEqual(s.jobs.map(\.0), Array(urls.dropFirst()))
        XCTAssertTrue(s.jobs.allSatisfy { $0.1.film.texture.formatMM == 24.9 && $0.1.develop.ev == 1.25 && $0.1.output.mono })
        s.select(2, multiple: true)
        s.select(1, multiple: true)
        XCTAssertTrue(s.jobs.isEmpty)
        s.selectAll()
        XCTAssertEqual(s.remove(all: false), urls)
        XCTAssertNil(s.active)
    }

    func testOutputAndCustomSize() {
        var s = PocketSession()
        s.add([URL(fileURLWithPath: "a.dng")])
        s.edit { $0.output.delivery = .appleJPEG }
        s.edit { $0.output.quality = 87 }
        s.edit { $0.output.delivery = .appleHEIC }
        XCTAssertEqual(s.output.quality, 95)
        s.edit { $0.output.delivery = .ultraJPEG }
        XCTAssertEqual(s.output.quality, 87)
        s.chooseSize(edge: 3072, isCustom: true)
        XCTAssertTrue(s.custom)
        s.chooseSize(edge: nil)
        XCTAssertNil(s.output.longEdge)
        s.chooseSize(edge: nil, isCustom: true)
        XCTAssertEqual(s.output.dimensions(width: 8064, height: 6048).height, 2304)
        XCTAssertEqual(s.output.dimensions(width: 1024, height: 768).width, 1024)
    }
}

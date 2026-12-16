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
            let bounds = CGRect(x: 0, y: 0, width: w, height: h)
            let safe = CGRect(x: 13, y: 47, width: w-25, height: h-73)
            let p = PocketLayout(bounds: bounds, safe: safe)
            XCTAssertEqual(p.sidebar, w > h)
            let frames = [p.toolbar,p.canvas,p.strip,p.meter,p.tools]
            for (i, frame) in frames.enumerated() {
                XCTAssertTrue(safe.contains(frame))
                XCTAssertFalse(frames.dropFirst(i+1).contains(where: frame.intersects))
            }
            XCTAssertGreaterThanOrEqual(p.canvas.height, 184)
            XCTAssertGreaterThanOrEqual(p.tools.width, 268)
            let large = PocketLayout(bounds: bounds, safe: safe, immersive: true)
            XCTAssertTrue(large.canvas.contains(p.canvas))
            XCTAssertTrue(large.tools.isEmpty && large.meter.isEmpty && large.strip.isEmpty)
        }
    }

    func testOuterCameraReservesJustTheTopOfTheScreen() {
        let bounds = CGRect(x: 0, y: 0, width: 466, height: 678)
        let safe = CGRect(x: 0, y: 0, width: 382, height: 644)
        let camera = CGRect(x: 382, y: 0, width: 84, height: 82)
        let outer = PocketLayout(bounds: bounds, safe: safe, occlusions: [camera])
        XCTAssertFalse(outer.toolbar.intersects(camera))
        XCTAssertEqual(outer.canvas.minY, camera.maxY)
        XCTAssertEqual(outer.tools.width, bounds.width)
        XCTAssertEqual(outer.strip.union(outer.meter).width, bounds.width)
        XCTAssertGreaterThan(outer.meter.height, 60)
        XCTAssertGreaterThan(outer.canvas.height, 285)
        let landscape = PocketLayout(bounds: bounds, safe: safe, occlusions: [CGRect(x: 382, y: 0, width: 84, height: 610)])
        XCTAssertEqual(landscape.tools.maxX, safe.maxX)
    }

    func testFoldFollowsTheDivisionInsteadOfTheSafeAreaCenter() {
        let bounds = CGRect(x: 0, y: 0, width: 951, height: 669)
        let safe = CGRect(x: 0, y: 0, width: 951, height: 635)
        let seam = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        let half = PocketLayout(bounds: bounds, safe: safe, division: seam)
        XCTAssertEqual(half.canvas.maxX, seam.midX)
        XCTAssertEqual(half.tools.minX, seam.midX)
        XCTAssertEqual(half.tools.minX+half.leadingClearance, seam.maxX)
        XCTAssertEqual(half.strip.maxX, seam.minX)
        XCTAssertLessThan(half.modeCenterX+120, seam.minX)
        let flat = PocketLayout(bounds: bounds, safe: safe, unfolded: true)
        XCTAssertGreaterThan(flat.canvas.width, 600)
        XCTAssertEqual(flat.meter.height - 40, 112)
        XCTAssertEqual(flat.tools.maxX, bounds.maxX)
        XCTAssertGreaterThanOrEqual(flat.tools.height, 360)
    }

    func testPortraitUsesBothSidesOfTheDisplay() {
        let bounds = CGRect(x: 0, y: 0, width: 669, height: 951)
        let safe = CGRect(x: 0, y: 0, width: 669, height: 917)
        let seam = CGRect(x: 0, y: 455.5, width: 669, height: 40)
        let half = PocketLayout(bounds: bounds, safe: safe, division: seam)
        XCTAssertEqual(half.canvas.maxY, seam.midY)
        XCTAssertGreaterThanOrEqual(half.strip.minY, seam.maxY)
        let flat = PocketLayout(bounds: bounds, safe: safe, unfolded: true)
        XCTAssertEqual(flat.meter.height - 27, 41)
        XCTAssertFalse(flat.sidebar)
        XCTAssertEqual(flat.canvas.width, bounds.width)
        XCTAssertGreaterThanOrEqual(flat.canvas.height, bounds.width*0.75)
        XCTAssertEqual(flat.tools.width, bounds.width)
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

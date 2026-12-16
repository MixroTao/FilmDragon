import XCTest

/// Run on a dedicated simulator. Supplying a DNG in Documents also exercises
/// the editor during a real hinge transition without bundling a test image.
@MainActor
final class DuoTests: XCTestCase {
    func testBasicTools() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-MobileSample", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tabs = app.segmentedControls["editor.tabs"]
        guard tabs.waitForExistence(timeout: 15) else {
            if app.buttons["import.photos"].exists { throw XCTSkip("Place one DNG in Documents") }
            return XCTFail("No controls")
        }
        let caption = app.staticTexts["viewer.caption"]
        XCTAssertTrue(caption.waitForExistence(timeout: 20))
        let canvas = app.otherElements["viewer.canvas"]
        XCTAssertTrue(canvas.frame.contains(caption.frame))
        XCTAssertEqual(canvas.frame.midX, caption.frame.midX, accuracy: 1)
        tabs.buttons.element(boundBy: 1).tap()
        let simulation = app.switches["film.enabled"]
        XCTAssertTrue(simulation.waitForExistence(timeout: 5))
        let export = app.buttons["editor.export"]
        XCTAssertEqual(export.frame.minY, tabs.frame.minY, accuracy: 1)
        XCTAssertEqual(export.frame.maxY, tabs.frame.maxY, accuracy: 1)
        let controls = app.scrollViews["editor.controls"]
        for toggle in [simulation, app.switches["film.texture"]] {
            XCTAssertLessThanOrEqual(toggle.frame.maxX, export.frame.maxX+1)
            XCTAssertGreaterThanOrEqual(controls.frame.maxX - toggle.frame.maxX, 9)
        }
        simulation.tap()
        XCTAssertEqual(simulation.value as? String, "1")
        let lens = app.buttons["viewer.loupe"]
        lens.tap()
        XCTAssertEqual(lens.value as? String, "On")
        tabs.buttons.element(boundBy: 2).tap()
        let custom = app.buttons["Custom"]
        XCTAssertTrue(custom.waitForExistence(timeout: 3))
        custom.tap()
        XCTAssertTrue(app.sliders["Long edge"].waitForExistence(timeout: 3))
        app.buttons["3K"].tap()
        XCTAssertFalse(app.sliders["Long edge"].exists)
    }

    func testFoldWhileEditing() throws {
        #if compiler(>=6.4) && targetEnvironment(simulator)
        let device = XCUIDevice.shared
        guard let hinge = device.hinge else { throw XCTSkip("Requires iPhone Duo") }
        let original = hinge.angle
        defer { hinge.angle = original }
        let app = XCUIApplication()
        app.launchArguments += ["-MobileSample", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let lens = app.buttons["viewer.loupe"]
        guard lens.waitForExistence(timeout: 20) else {
            if app.buttons["import.photos"].exists { throw XCTSkip("Add a DNG to the test simulator's Documents directory") }
            return XCTFail("The editor failed to open")
        }
        let export = app.buttons["editor.export"]
        let film = app.segmentedControls["editor.tabs"].buttons.element(boundBy: 1)
        film.tap()
        let simulation = app.switches["film.enabled"]
        XCTAssertTrue(simulation.waitForExistence(timeout: 5))
        if simulation.value as? String != "1" { simulation.tap() }
        lens.tap()
        for (name, angle) in [("Outer", CGFloat.zero), ("Inner", CGFloat.pi), ("Closed", CGFloat.zero)] {
            hinge.angle = angle
            let sidebar = angle > 0
            let match = NSPredicate { _,_ in
                guard export.exists, lens.exists, film.exists else { return false }
                return (export.frame.midY < app.frame.midY) == sidebar
            }
            let expectation = XCTNSPredicateExpectation(predicate: match, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 12), .completed, name)
            XCTAssertTrue(simulation.isHittable)
            XCTAssertEqual(simulation.value as? String, "1")
            XCTAssertTrue(film.isSelected)
            XCTAssertTrue(lens.isHittable && export.isHittable)
            XCTAssertEqual(lens.value as? String, "开")
            XCTAssertFalse(lens.frame.intersects(export.frame))
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
        }
        #else
        throw XCTSkip("Requires the iOS 27.1 simulator SDK or later")
        #endif
    }
}

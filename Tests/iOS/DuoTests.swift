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

    private func capture(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testViewerGestures() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-MobileSample", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        guard app.staticTexts["viewer.caption"].waitForExistence(timeout: 20) else {
            if app.buttons["import.photos"].exists { throw XCTSkip("Add a DNG in Documents") }
            return XCTFail("No photo")
        }
        let canvas = app.otherElements["viewer.canvas"]
        let tabs = app.segmentedControls["editor.tabs"]
        let full = app.buttons["viewer.fullscreen"]
        let zoom = app.buttons["viewer.zoom"]
        XCTAssertLessThanOrEqual(full.frame.maxX, zoom.frame.minX + 1)
        let original = canvas.frame
        canvas.tap()
        canvas.doubleTap()
        XCTAssertTrue(tabs.isHittable)
        XCTAssertEqual(canvas.frame, original)
        XCTAssertTrue((zoom.value as? String ?? "").isEmpty)
        full.tap()
        XCTAssertFalse(tabs.exists)
        XCTAssertGreaterThan(canvas.frame.width*canvas.frame.height, original.width*original.height)
        full.tap()
        XCTAssertTrue(tabs.waitForExistence(timeout: 3))
        app.buttons["viewer.loupe"].tap()
        let lens = app.staticTexts["viewer.lensPower"]
        XCTAssertTrue(lens.waitForExistence(timeout: 3))
        let center = lens.frame.midX
        for (i,x) in [0.12,0.72].enumerated() {
            let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.30))
            start.tap()
            let previous = center + 24*CGFloat(i)
            XCTAssertEqual(lens.frame.midX, previous, accuracy: 4)
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 24, dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertEqual(lens.frame.midX, previous+24, accuracy: 4)
        }
        app.segmentedControls["viewer.mode"].buttons["分屏"].tap()
        capture(app, "Split")
        app.buttons["viewer.loupe"].tap()
        app.segmentedControls["viewer.mode"].buttons["HDR"].tap()
        canvas.pinch(withScale: 1.7, velocity: 1)
        XCTAssertTrue((zoom.value as? String)?.hasSuffix("%") == true)
    }

    func testCoverRotation() throws {
        #if compiler(>=6.4) && targetEnvironment(simulator)
        let device = XCUIDevice.shared
        guard let hinge = device.hinge else { throw XCTSkip("Requires iPhone Duo") }
        let angle = hinge.angle, direction = device.orientation
        defer { device.orientation = direction; hinge.angle = angle }
        device.orientation = .portrait
        hinge.angle = 0
        let app = XCUIApplication()
        app.launchArguments += ["-MobileSample"]
        app.launch()
        let root = app.otherElements["editor.root"]
        let canvas = app.otherElements["viewer.canvas"]
        guard canvas.waitForExistence(timeout: 15) else { throw XCTSkip("Add a DNG in Documents") }
        device.orientation = .landscapeRight
        XCTAssertLessThan(root.frame.width, root.frame.height)
        XCTAssertEqual(canvas.frame.width, root.frame.width, accuracy: 1)
        device.orientation = .landscapeLeft
        XCTAssertGreaterThan(root.frame.width, root.frame.height)
        XCTAssertEqual(canvas.frame.minX, root.frame.minX, accuracy: 1)
        hinge.angle = .pi
        device.orientation = .portrait
        XCTAssertTrue(app.buttons["editor.export"].waitForExistence(timeout: 5))
        device.orientation = .portraitUpsideDown
        XCTAssertTrue(app.buttons["editor.export"].isHittable)
        #endif
    }

    func testFoldWhileEditing() throws {
        #if compiler(>=6.4) && targetEnvironment(simulator)
        let device = XCUIDevice.shared
        guard let hinge = device.hinge else { throw XCTSkip("Requires iPhone Duo") }
        let original = hinge.angle, orientation = device.orientation
        defer { device.orientation = orientation; hinge.angle = original }
        device.orientation = .portrait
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
        let canvas = app.otherElements["viewer.canvas"]
        let controls = app.scrollViews["editor.controls"]
        let scope = app.descendants(matching: .any)["editor.histogram"]
        // XCUIApplication.frame uses a fixed portrait coordinate space.
        // Compare the children against the rotated editor window instead.
        let root = app.otherElements["editor.root"]
        let poses: [(String, CGFloat, UIDeviceOrientation)] = [
            ("Outer", 0, .portrait), ("Inner", .pi, .portrait), ("Half", .pi/2, .portrait),
            ("Flat", .pi, .portrait), ("Upright", .pi, .landscapeLeft),
            ("Table", .pi/2, .landscapeLeft), ("Closed", 0, .portrait)
        ]
        for (name, angle, direction) in poses {
            if device.orientation != direction { device.orientation = direction }
            if abs(hinge.angle - angle) > 0.01 { hinge.angle = angle }
            // The Duo's hardware portrait orientation is wide on the inner screen.
            let sidebar = angle > 0 && direction == .portrait
            let bent = angle == .pi/2
            let match = NSPredicate { _,_ in
                // During the hinge animation the destination frames can be
                // reported before hit testing has switched to the new layout.
                guard canvas.exists, controls.exists, simulation.isHittable,
                      lens.isHittable, export.isHittable else { return false }
                let image = canvas.frame, window = root.frame
                if sidebar {
                    return bent ? abs(image.maxX-window.midX) < 2
                                : image.maxX > window.midX+40 && image.maxX < window.maxX-100
                }
                guard abs(image.width-window.width) < 2 else { return false }
                if bent { return abs(image.maxY-window.midY) < 2 }
                return angle == 0 ? window.width < 540 : image.maxY > window.midY+30
            }
            let expectation = XCTNSPredicateExpectation(predicate: match, object: app)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 12), .completed, name)
            XCTAssertTrue(simulation.isHittable)
            XCTAssertEqual(simulation.value as? String, "1")
            XCTAssertTrue(film.isSelected)
            XCTAssertTrue(lens.isHittable && export.isHittable)
            XCTAssertEqual(lens.value as? String, "开")
            XCTAssertFalse(lens.frame.intersects(export.frame))
            XCTAssertEqual(controls.frame.maxX, root.frame.maxX, accuracy: 1, name)
            XCTAssertFalse(scope.frame.intersects(controls.frame))
            XCTAssertGreaterThan(scope.frame.height, sidebar ? 100 : 30)
            if name == "Flat" { XCTAssertEqual(scope.frame.height, 112, accuracy: 1) }
            if name == "Upright" { XCTAssertEqual(scope.frame.height, 41, accuracy: 1) }
            if sidebar {
                XCTAssertEqual(canvas.frame.maxX, controls.frame.minX, accuracy: 1)
                if bent {
                    XCTAssertLessThan(app.segmentedControls["viewer.mode"].frame.maxX, root.frame.midX-18)
                }
            } else {
                XCTAssertEqual(controls.frame.width, root.frame.width, accuracy: 1)
                XCTAssertLessThanOrEqual(canvas.frame.maxY, controls.frame.minY)
            }
            capture(app, name)
            if name == "Outer" {
                let format = app.buttons["画幅"]
                XCTAssertTrue(controls.frame.contains(format.frame))
            }
            if ["Flat", "Half", "Upright"].contains(name) {
                // Exercise taps again after rotation and measure the usable slider track.
                lens.tap()
                let tabs = app.segmentedControls["editor.tabs"]
                tabs.buttons.element(boundBy: 0).tap()
                let exposure = app.sliders.firstMatch
                XCTAssertTrue(exposure.waitForExistence(timeout: 5))
                XCTAssertGreaterThan(exposure.frame.width, sidebar ? 110 : root.frame.width * 0.65)
                capture(app, name+"Tone")
                film.tap()
                lens.tap()
            }
        }
        #else
        throw XCTSkip("Requires the iOS 27.1 simulator SDK or later")
        #endif
    }
}

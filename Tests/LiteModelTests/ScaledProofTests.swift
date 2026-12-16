import XCTest
@testable import FilmCore

final class ScaledProofTests: XCTestCase {
    func testFinishScaledNegativeAtNativeAspect() throws {
        let renderer = try Renderer()
        var recipe = Recipe()
        recipe.output.longEdge = 256
        recipe.output.pipeline = .parametric
        let raw = try renderer.target(width: 265, height: 198) { _,_ in .init(repeating: 0.18) }
        let size = recipe.output.dimensions(width: 4032, height: 3024)
        let frame = try renderer.develop(raw, recipe: recipe, targetSize: size)
        XCTAssertEqual(frame.width, 256)
        XCTAssertEqual(frame.height, 192)
        XCTAssertThrowsError(try renderer.develop(raw, recipe: recipe, targetSize: (4032,3024)))
    }
}

import XCTest
import Metal
@testable import FilmCore

final class PeripheralLightTests: XCTestCase {
    private let field = CanonLensMetadata.Curve(points:[[0,1],[1600,0.8],[2800,0.48],[4100,0.15]])

    private func measure(_ left:Float, _ right:Float, portrait:Bool=false,
                         exposure:Float=0, flat:Bool=false) throws -> Float? {
        let w=portrait ? 190:285, h=portrait ? 285:190
        let model=try XCTUnwrap(PeripheralLight(field,crop:1))
        let identity=CanonLensMetadata.Curve(points:[[0,1],[4200,1]])
        let warp=try XCTUnwrap(CanonLensMetadata.Warp(identity,halfDiagonal:3786,shortSide:2100))
        let cx=Float(w-1)*0.5, cy=Float(h-1)*0.5
        var preview=[SIMD4<Float>](), scene=[SIMD4<Float>]()
        for y in 0..<h {
            for x in 0..<w {
                let radius=hypot(Float(x)-cx,Float(y)-cy)/(0.5*hypot(Float(w),Float(h)))
                let strength=(portrait ? Float(y)-cy : Float(x)-cx)<0 ? left:right
                let band=flat ? 1:((portrait ? x:y)/5)%7
                let gray=exp2f(-6+Float(band)*0.5)
                // Different global exposure and response in each render.
                let raw=powf(gray,0.85)*exp2f(exposure+strength*model.gainEV(radius))
                preview.append([gray,gray,gray,1])
                scene.append([raw,raw,raw,1])
            }
        }
        return model.estimate(scene:scene,preview:preview,width:w,height:h,warp:warp)
    }

    func testSameRadialSlopeDespiteExposureAndOrientation() throws {
        for portrait in [true,false] {
            for ev:Float in [-0.75,0.25] {
                let measured=try XCTUnwrap(measure(0.56,0.56,portrait:portrait,exposure:ev))
                XCTAssertEqual(measured,0.56,accuracy:0.025)
            }
        }
    }

    func testNoEstimateWithoutReliableCoverage() throws {
        XCTAssertNil(try measure(0,0))
        XCTAssertNil(try measure(-0.3,-0.3))
        XCTAssertNil(try measure(0.5,0.05))
        XCTAssertNil(try measure(0.6,0.6,flat:true))
        XCTAssertNil(PeripheralLight(field,crop:0.9))
        XCTAssertNil(PeripheralLight(.init(points:[[0,1],[2000,0.42],[4200,0.7]]),crop:1))
        XCTAssertNil(PeripheralLight(.init(points:[[0,1],[4200,0.001]]),crop:1))
    }

    func testLimitIsAppliedToTheStrength() throws {
        let model=try XCTUnwrap(PeripheralLight(field,crop:1))
        let strength=try XCTUnwrap(measure(1,1))
        XCTAssertEqual(strength*model.gainEV(1),2,accuracy:0.001)
    }

    func testMetalRespectsSourceRadiusAndInverseGain() throws {
        let engine=try Renderer()
        let w=301, h=201
        let input=try engine.target(width:w,height:h) { _,_ in [-0.25,0.5,5] }
        let model=try XCTUnwrap(PeripheralLight(field,crop:1))
        let curve=CanonLensMetadata.Curve(points:[[0,1],[4200,0.87]])
        let warp=try XCTUnwrap(CanonLensMetadata.Warp(curve,halfDiagonal:3786,shortSide:2100))
        let lens=LensProfile(name:"Test",distortion:nil,shading:nil,managedShading:true,
                             embeddedWarp:warp,peripheralLight:model,lightReduction:0.6)
        XCTAssertEqual(lens.support,.profile(name:"Test",distortion:true,shading:true))
        var d=Develop()
        func apply() throws -> MTLBuffer {
            try engine.correctLens(input.linear,width:w,height:h,profile:lens,develop:d)
        }
        let r=hypot(Float(w-1),Float(h-1))/hypot(Float(w),Float(h))
        for warpOn in [true,false] {
            d.correctDistortion=warpOn
            let out=try apply()
            let px=out.contents().assumingMemoryBound(to:HalfPixel.self)
            XCTAssertEqual(RGB(px[w*(h/2)+w/2]),[-0.25,0.5,5])
            let factor=warpOn ? warp.factor(at:r):1
            let inv=exp2f(0.6*model.gainEV(r*factor))
            XCTAssertEqual(px[0],px[w*h-1])
            XCTAssertEqual(RGB(px[0]).z,5/inv,accuracy:0.003)
            XCTAssertEqual(RGB(px[0]).x,-0.25/inv,accuracy:0.001)
            XCTAssertEqual(RGB(px[0]).y,0.5/inv,accuracy:0.001)
            XCTAssertEqual(HalfBits.read(px[0].w),inv,accuracy:0.004)
            XCTAssertEqual(RGB(px[0]).z*HalfBits.read(px[0].w),5,accuracy:0.007)
        }
        d.correctVignetting=false
        XCTAssertTrue(try apply() === input.linear)
        d.correctDistortion=true
        let geometry=try apply()
        XCTAssertEqual(geometry.contents().assumingMemoryBound(to:HalfPixel.self)[0],
                       input.linear.contents().assumingMemoryBound(to:HalfPixel.self)[0])
        d.lensCorrection=false
        d.correctVignetting=true
        XCTAssertTrue(try apply() === input.linear)
    }
}

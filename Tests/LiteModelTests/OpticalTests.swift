import XCTest
import Metal
@testable import FilmCore

final class OpticalTests: XCTestCase {
    func testSystemManagedCorrectionBlocksProfileFallback() {
        XCTAssertEqual(LensSupport.native(supported:false,enabled:true),.managed)
        XCTAssertFalse(LensSupport.managed.canToggle)
        XCTAssertEqual(LensSupport.native(supported:false,enabled:false),.unavailable)
        XCTAssertFalse(LensSupport.unavailable.canToggle)
        for on in [true,false] {
            XCTAssertEqual(LensSupport.native(supported:true,enabled:on),.apple)
        }
        XCTAssertTrue(LensSupport.apple.canToggle)
        XCTAssertTrue(LensSupport.profile(name:"Test",distortion:true,shading:false).canToggle)
    }

    func testDecodeCacheTracksOpticsButIgnoresTone() {
        let initial=Develop().decodeSettings
        var grade=Develop()
        grade.ev=1
        grade.highlightEV=0.5
        grade.useOOTF.toggle()
        grade.matchPreview.toggle()
        XCTAssertEqual(grade.decodeSettings,initial)
        for option in [\Develop.lensCorrection,\Develop.correctDistortion,\Develop.correctVignetting] {
            var edit=grade
            edit[keyPath:option]=false
            XCTAssertNotEqual(edit.decodeSettings,initial)
        }
    }

    func testFullFramePrime() throws {
        let tags:[String:Any]=["{TIFF}":["Make":"Canon"],"{Exif}":["FocalPlaneResolutionUnit":2,
            "FocalPlaneXResolution":4922.2,"FNumber":1.2,"FocalLength":45,"LensModel":"RF45mm F1.2 STM"]]
        let p=try XCTUnwrap(LensProfile.match(properties:tags,size:CGSize(width:6960,height:4640),extension:"cr3"))
        XCTAssertEqual(p.distortion?.coefficients,[-0.010537,0.0279611,-0.0682094])
        XCTAssertEqual(p.shading?.coefficients,[-0.8827,-0.4408,0.4338])
        XCTAssertEqual(try XCTUnwrap(p.shading).coverage,1,accuracy:0.005)
    }

    func testPassThroughAndShading() throws {
        let engine=try Renderer()
        let image=try engine.target(width:301,height:201) { _,_ in [-0.125,0.5,3] }
        let profile=try XCTUnwrap(LensProfile.match(name:"RF50mm F1.8 STM",crop:1,focal:50,aperture:1.8))
        var d=Develop()
        func apply(_ lens:LensProfile?) throws -> MTLBuffer {
            try engine.correctLens(image.linear,width:301,height:201,profile:lens,develop:d)
        }
        XCTAssertTrue(try apply(nil) === image.linear)
        d.lensCorrection=false
        XCTAssertTrue(try apply(profile) === image.linear)
        d.lensCorrection=true
        d.correctDistortion=false
        let result=try apply(profile)
        let p=result.contents().assumingMemoryBound(to:HalfPixel.self)
        XCTAssertEqual(RGB(p[100*301+150]),[-0.125,0.5,3])
        XCTAssertEqual(p[0],p[301*201-1])
        XCTAssertEqual(RGB(p[0]),[-0.5,2,12]) // capped at +2 EV
        XCTAssertEqual(HalfBits.read(p[0].w),0.25)
        XCTAssertEqual(HalfBits.read(p[100*301+150].w),1)
        let r2:Float=100*100*4/(301*301+201*201)
        let expected=3/(1+r2*(-1.8308+r2*(1.8716-0.866*r2)))
        XCTAssertEqual(RGB(p[100*301+250]).z,expected,accuracy:0.004)
        d.correctVignetting=false
        XCTAssertTrue(try apply(profile) === image.linear)
    }

    func testLiftedCornersDoNotTriggerSensorClipping() throws {
        let engine=try Renderer()
        let image=try engine.target(width:301,height:201) { _,_ in [0.30,0.25,0.225] }
        let profile=try XCTUnwrap(LensProfile.match(name:"RF50mm F1.8 STM",crop:1,focal:50,aperture:1.8))
        var recipe=Recipe()
        recipe.develop.correctDistortion=false
        let buffer=try engine.correctLens(image.linear,width:301,height:201,profile:profile,develop:recipe.develop)
        let raw=RawFrame(width:301,height:201,linear:buffer,recoveryWhite:1)
        let frame=try engine.develop(raw,recipe:recipe)
        recipe.develop.recoverHighlights=false
        let reference=try engine.develop(raw,recipe:recipe)
        XCTAssertEqual(frame.hdrValue(x:8,y:8),reference.hdrValue(x:8,y:8))
    }

    func testWarpGeometryInBothOrientations() throws {
        let engine=try Renderer()
        let profile=try XCTUnwrap(LensProfile.match(name:"RF16mm F2.8 STM",crop:1,focal:16,aperture:2.8))
        var d=Develop()
        d.correctVignetting=false
        for (w,h) in [(301,201),(201,301)] {
            let source=try engine.target(width:w,height:h) { x,y in
                [Float(x-w/2)/100,Float(y-h/2)/100,8]
            }
            let buffer=try engine.correctLens(source.linear,width:w,height:h,profile:profile,develop:d)
            let p=buffer.contents().assumingMemoryBound(to:HalfPixel.self)
            XCTAssertEqual(RGB(p[h/2*w+w/2]),[0,0,8])
            let edge=RGB(p[0])
            XCTAssertEqual(edge.z,8)
            XCTAssertLessThan(abs(edge.x),Float(w/2)/100)
            XCTAssertLessThan(abs(edge.y),Float(h/2)/100)
            let opposite=RGB(p[w*h-1])
            XCTAssertEqual(edge.x,-opposite.x,accuracy:0.001)
            XCTAssertEqual(edge.y,-opposite.y,accuracy:0.001)
            // Validate an actual transformed corner against the PTLens model.
            let r=hypot(Float(w/2),Float(h/2))*hypot(Float(1.5),1)/hypot(Float(w)/2,Float(h)/2)
            let k:Float=1+0.0240971*(r*r*r-1)-0.0938243*(r*r-1)-0.0165449*(r-1)
            XCTAssertEqual(opposite.x,Float(w/2)*k/100,accuracy:0.001)
        }
    }

    func testEveryProfileFitsTheSource() {
        for p in LensProfile.entries {
            for row in p.distortion {
                let coeff=SIMD3<Float>(row[1],row[2],row[3])
                let s=LensProfile.inscribedScale(width:6001,height:4001,norm:0.0005,coeff:coeff)
                XCTAssertGreaterThan(s,0.5)
                for i in 0...80 {
                    let r=s*(1+Float(i)/80*0.803)
                    let factor=s*(((coeff.x*r+coeff.y)*r+coeff.z)*r+1-coeff.sum())
                    XCTAssertLessThanOrEqual(factor,1.0001,p.names[0])
                    XCTAssertGreaterThan(factor,0.1,p.names[0])
                }
            }
        }
    }
}

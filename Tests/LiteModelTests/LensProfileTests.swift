import XCTest
import ImageIO
@testable import FilmCore

final class LensProfileTests: XCTestCase {
    func testBundledData() {
        XCTAssertEqual(LensProfile.entries.count,197)
        for entry in LensProfile.entries {
            XCTAssertFalse(entry.names.isEmpty)
            XCTAssertTrue((1...1.7).contains(entry.crop))
            for row in entry.distortion { XCTAssertEqual(row.count,4); XCTAssertTrue(row.allSatisfy(\.isFinite)) }
            for row in entry.shading { XCTAssertEqual(row.count,5); XCTAssertTrue(row.allSatisfy(\.isFinite)) }
            XCTAssertEqual(Set(entry.distortion.map{$0[0]}).count,entry.distortion.count)
        }
    }

    func testModelAndAperture() throws {
        let a=try XCTUnwrap(LensProfile.match(name:"RF50mm F1.8 STM",crop:1,focal:50,aperture:1.8))
        XCTAssertEqual(a.distortion?.coefficients,[0.002,-0.009,0.014])
        XCTAssertEqual(a.shading?.coefficients,[-1.8308,1.8716,-0.866])
        let b=try XCTUnwrap(LensProfile.match(name:"Canon RF 50mm f/1.8 STM",crop:1,focal:50,aperture:2.15))
        XCTAssertEqual(try XCTUnwrap(b.shading).coefficients.x,-1.05485,accuracy:0.0001)
        XCTAssertNil(LensProfile.match(name:"RF50mm F1.8 STM II",crop:1,focal:50,aperture:2))
        XCTAssertNil(LensProfile.match(name:"RF50mm F1.8 STM",crop:1,focal:85,aperture:2))
        XCTAssertNil(LensProfile.match(name:"RF50mm F1.8 STM",crop:1,focal:50,aperture:nil)?.shading)
        XCTAssertNil(LensProfile.match(name:"RF-S18-45mm F4.5-6.3 IS STM",crop:1,focal:20,aperture:5.6))
        let zoom=try XCTUnwrap(LensProfile.match(name:"EF-S17-85mm f/4-5.6 IS USM",crop:1.61,focal:38,aperture:8))
        XCTAssertEqual(try XCTUnwrap(zoom.distortion).coefficients.x,0.00209933,accuracy:0.00001)
    }

    func testInCameraCrop() throws {
        let tags:[String:Any]=["{TIFF}":["Make":"Canon"],"{Exif}":["FocalPlaneResolutionUnit":2,
            "FocalPlaneXResolution":4409.89,"FNumber":8,"FocalLength":50,"LensModel":"RF50mm F1.8 STM"]]
        let size=CGSize(width:2592,height:3888)
        let p=try XCTUnwrap(LensProfile.match(properties:tags,size:size,extension:"CR3"))
        XCTAssertEqual(try XCTUnwrap(p.distortion).coverage,0.622,accuracy:0.003)
        XCTAssertNil(LensProfile.match(properties:tags,size:size,extension:"DNG"))
        XCTAssertNil(LensProfile.match(properties:tags,size:.zero,extension:"cr3"))
    }
}

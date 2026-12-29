import XCTest
import Metal
@testable import FilmCore

final class CanonLensMetadataTests: XCTestCase {
    // A synthetic ISO BMFF still. No camera files or copied capture metadata.
    private func fixture(light:UInt16 = 5100, radius:UInt16 = 2000, flat:Bool = false,
                         type:UInt16 = 14, wide:Bool = true, validOffset:Bool = true,
                         description:String = "CTMD", warp:[(UInt16,UInt16)] = []) -> Data {
        func big(_ value:Int) -> Data {
            withUnsafeBytes(of:UInt32(value).bigEndian) { Data($0) }
        }
        func small(_ value:UInt16) -> Data {
            withUnsafeBytes(of:value.littleEndian) { Data($0) }
        }
        func box(_ name:String, _ contents:Data) -> Data {
            big(contents.count+8)+Data(name.utf8)+contents
        }
        let file=box("ftyp",Data("crx ".utf8)+big(1))
        var values=[UInt16](repeating:0,count:164)
        values[0]=3
        values[1]=1  // independent colour count
        values[2]=UInt16(warp.count)
        for (k,point) in warp.enumerated() {
            values[141+k]=point.0
            values[118+k]=point.1
        }
        values[3]=8191
        values[4]=flat ? 8191:7100
        values[5]=flat ? 8191:light
        values[27]=900
        values[28]=radius
        let prefix=small(12)+small(0)+small(1)+Data(count:6)
        let record=small(340)+small(0)+small(type)+Data(count:6)+values.reduce(into:Data()) { $0.append(small($1)) }
        let media=box("mdat",prefix+record)
        let offset=big(validOffset ? file.count+8:0xffff_ffff)
        let offsets=box(wide ? "co64":"stco",big(0)+big(1)+(wide ? big(0):Data())+offset)
        let lengths=box("stsz",big(0)+big(0)+big(1)+big(prefix.count+record.count))
        let desc=box("stsd",big(0)+big(1)+box(description,Data(count:8)))
        let table=box("stbl",desc+lengths+offsets)
        return file+media+box("moov",box("trak",box("mdia",box("minf",table))))
    }

    func testReadsOnlyAStructuredIlluminationCurve() {
        func detected(_ input:Data) -> Bool { CanonLensMetadata.read(in:input)?.illumination != nil }
        XCTAssertTrue(detected(fixture()))
        XCTAssertTrue(detected(fixture(wide:false)))
        XCTAssertFalse(detected(fixture(flat:true)))
        XCTAssertFalse(detected(fixture(light:0)))
        XCTAssertFalse(detected(fixture(radius:899)))
        XCTAssertFalse(detected(fixture(type:8)))
        XCTAssertFalse(detected(fixture(validOffset:false)))
        XCTAssertFalse(detected(fixture(description:"CRAW")))
        let valid=fixture()
        for end in 0..<valid.count {
            XCTAssertFalse(detected(valid.prefix(end)))
        }
    }

    private func profile(_ file:URL, name:String = "RF45mm F1.2 STM", resolution:Float = 4922.2) -> LensProfile? {
        let tags:[String:Any]=["{TIFF}":["Make":"Canon"],"{Exif}":["FocalPlaneResolutionUnit":2,
            "FocalPlaneXResolution":resolution,"FNumber":1.2,"FocalLength":45,"LensModel":name]]
        return LensProfile.match(properties:tags,size:CGSize(width:6960,height:4640),extension:"cr3",url:file)
    }

    func testManagedShadingKeepsOnlyGeometry() throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".CR3")
        defer { try? FileManager.default.removeItem(at:file) }
        try fixture(type:8).write(to:file)
        let base=try XCTUnwrap(profile(file))
        try fixture().write(to:file,options:.atomic)
        let managed=try XCTUnwrap(profile(file))
        XCTAssertEqual(managed.support,.profile(name:base.name,distortion:true,shading:false,managedShading:true))
        var settings=Develop()
        let params=try XCTUnwrap(managed.parameters(width:3072,height:2048,develop:settings))
        XCTAssertEqual(params[2],.zero)
        settings.correctVignetting=false
        XCTAssertEqual(params,base.parameters(width:3072,height:2048,develop:settings))
        settings.correctVignetting=true
        settings.correctDistortion=false
        XCTAssertNil(managed.parameters(width:3072,height:2048,develop:settings))
        XCTAssertNotNil(base.parameters(width:3072,height:2048,develop:settings))
        try fixture(type:8).write(to:file,options:.atomic)
        XCTAssertEqual(profile(file)?.support,.profile(name:base.name,distortion:true,shading:true))
    }

    private let barrel:[(UInt16,UInt16)] = [(0,16384),(2000,15872),(4200,14336)]

    func testBadGeometryDoesNotDisableIlluminationDetection() throws {
        for bad:[(UInt16,UInt16)] in [
            [],[(1,16384),(4200,15000)],[(0,16000),(4200,15000)],
            [(0,16384),(4200,16384)],[(0,16384),(4200,0)],
            [(0,16384),(1500,15000),(1500,14600)],
            [(0,16384),(1800,15000),(1850,17600)]
        ] {
            let meta=try XCTUnwrap(CanonLensMetadata.read(in:fixture(warp:bad)))
            XCTAssertNotNil(meta.illumination)
            XCTAssertNil(meta.distortion)
        }
        let good=try XCTUnwrap(CanonLensMetadata.read(in:fixture(light:0,warp:barrel)))
        XCTAssertNil(good.illumination)
        XCTAssertEqual(good.distortion?.points.count,3)
    }

    func testEmbeddedGeometryUsesPhysicalRadiusAndFallsBackIndependently() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".CR3")
        defer { try? FileManager.default.removeItem(at:url) }
        try fixture(warp:barrel).write(to:url)
        let lens=try XCTUnwrap(profile(url))
        XCTAssertNil(lens.distortion)
        XCTAssertNotNil(lens.embeddedWarp)
        XCTAssertNotNil(profile(url,name:"Unlisted RF")?.embeddedWarp)
        let small=try XCTUnwrap(profile(url,resolution:7900)?.embeddedWarp)
        let large=try XCTUnwrap(lens.embeddedWarp)
        XCTAssertGreaterThan(small.factor(at:1),large.factor(at:1))
        let half=hypot(Float(6960),4640)*0.5*175*25.4/4922.2
        for t:Float in [0.03,0.35,0.62,0.9,1] {
            let k=large.factor(at:t), s=t*k*half
            let expected=s<=2000 ? 16384-512*s/2000 : 15872-1536*(s-2000)/2200
            XCTAssertEqual(k,expected/16384,accuracy:0.00001)
        }
        try fixture(warp:[(0,16384),(1200,15000)]).write(to:url,options:.atomic)
        XCTAssertNil(profile(url)?.embeddedWarp)
        XCTAssertNotNil(profile(url)?.distortion)
        XCTAssertNil(profile(url,name:"Unlisted RF"))
        try fixture(flat:true,warp:barrel).write(to:url,options:.atomic)
        XCTAssertNotNil(profile(url)?.shading)
    }

    func testPincushionFitsEvenWhenPeakIsBetweenSideAndCorner() throws {
        let meta=try XCTUnwrap(CanonLensMetadata.read(in:fixture(warp:[(0,16384),(3000,18000),(4200,17400)])))
        let warp=try XCTUnwrap(CanonLensMetadata.Warp(try XCTUnwrap(meta.distortion),
                                                  halfDiagonal:3800,shortSide:2100))
        for i in 0...1000 {
            let factor=warp.factor(at:Float(i)/1000)
            XCTAssertGreaterThan(factor,0.8)
            XCTAssertLessThanOrEqual(factor,1.00001)
        }
        XCTAssertEqual(warp.factor(at:3000/3800),1,accuracy:0.00001)
    }

    func testEmbeddedWarpOnMetal() throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".CR3")
        defer { try? FileManager.default.removeItem(at:file) }
        try fixture(warp:barrel).write(to:file)
        let lens=try XCTUnwrap(profile(file))
        let engine=try Renderer()
        for (w,h) in [(301,201),(201,301)] {
            let input=try engine.target(width:w,height:h) { x,y in
                [Float(x-w/2)/100,Float(y-h/2)/100,4]
            }
            var d=Develop()
            d.correctDistortion=false
            XCTAssertTrue(try engine.correctLens(input.linear,width:w,height:h,profile:lens,develop:d) === input.linear)
            d.correctDistortion=true
            let output=try engine.correctLens(input.linear,width:w,height:h,profile:lens,develop:d)
            let px=output.contents().assumingMemoryBound(to:HalfPixel.self)
            XCTAssertEqual(RGB(px[w*(h/2)+w/2]),[0,0,4])
            let k=try XCTUnwrap(lens.embeddedWarp).factor(at:hypot(Float(w-1),Float(h-1))/hypot(Float(w),Float(h)))
            XCTAssertEqual(RGB(px[0]).x,Float(-w/2)*k/100,accuracy:0.001)
            XCTAssertEqual(RGB(px[0]).y,Float(-h/2)*k/100,accuracy:0.001)
            XCTAssertEqual(RGB(px[0]).z,4)
            XCTAssertEqual(HalfBits.read(px[0].w),1)
        }
    }
}

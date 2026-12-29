import XCTest
@testable import FilmCore

final class CanonLensMetadataTests: XCTestCase {
    // A synthetic ISO BMFF still. No camera files or copied capture metadata.
    private func fixture(light:UInt16 = 5100, radius:UInt16 = 2000, flat:Bool = false,
                         type:UInt16 = 14, wide:Bool = true, validOffset:Bool = true,
                         description:String = "CTMD") -> Data {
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
        XCTAssertTrue(CanonLensMetadata.hasIllumination(in:fixture()))
        XCTAssertTrue(CanonLensMetadata.hasIllumination(in:fixture(wide:false)))
        XCTAssertFalse(CanonLensMetadata.hasIllumination(in:fixture(flat:true)))
        XCTAssertFalse(CanonLensMetadata.hasIllumination(in:fixture(light:0)))
        XCTAssertFalse(CanonLensMetadata.hasIllumination(in:fixture(radius:899)))
        XCTAssertFalse(CanonLensMetadata.hasIllumination(in:fixture(type:8)))
        XCTAssertFalse(CanonLensMetadata.hasIllumination(in:fixture(validOffset:false)))
        XCTAssertFalse(CanonLensMetadata.hasIllumination(in:fixture(description:"CRAW")))
        let valid=fixture()
        for end in 0..<valid.count {
            XCTAssertFalse(CanonLensMetadata.hasIllumination(in:valid.prefix(end)))
        }
    }

    func testManagedShadingKeepsOnlyGeometry() throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".CR3")
        defer { try? FileManager.default.removeItem(at:file) }
        try fixture().write(to:file)
        let base=try XCTUnwrap(LensProfile.match(name:"RF45mm F1.2 STM",crop:1,focal:45,aperture:1.2))
        let managed=base.resolved(for:file)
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
        XCTAssertEqual(base.resolved(for:file).support,.profile(name:base.name,distortion:true,shading:true))
    }
}

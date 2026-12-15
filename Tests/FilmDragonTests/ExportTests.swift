import XCTest
@testable import FilmCore
@testable import FilmDragon

final class ExportTests:XCTestCase {
    func testVersionedExport() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        var recipe=Recipe()
        recipe.output.delivery = .appleHEIC
        let a=Shot(dir.appendingPathComponent("one/Image.dng"),recipe)
        let b=Shot(dir.appendingPathComponent("two/Image.nef"),recipe)
        var names=Set<String>()
        let first=Job(a,folder:dir,output:recipe.output,reserved:&names)
        let next=Job(b,folder:dir,output:recipe.output,reserved:&names)
        XCTAssertEqual(first.target.lastPathComponent,"Image_PQ_monogainmap_applehdr.heic")
        XCTAssertEqual(next.target.lastPathComponent,"Image_PQ_monogainmap_applehdr_V2.heic")
        let old=Data([1,2])
        try old.write(to:first.target)
        try old.write(to:next.target)
        let image=Encoded(data:Data([3,4]),delivery:.appleHEIC,mapWidth:1,mapHeight:1,
                          fileHeadroom:2,minimumGain:nil,maximumGain:nil,timings:[])
        let actual=try first.write(image)
        XCTAssertEqual(actual.target.lastPathComponent,"Image_PQ_monogainmap_applehdr_V3.heic")
        XCTAssertEqual(try Data(contentsOf:first.target),old)
        XCTAssertEqual(try Data(contentsOf:next.target),old)
        XCTAssertEqual(try Data(contentsOf:actual.target),image.data)
        names.removeAll()
        let later=Job(b,folder:dir,output:recipe.output,reserved:&names)
        XCTAssertEqual(later.target.lastPathComponent,"Image_PQ_monogainmap_applehdr_V4.heic")
        recipe.output.overwrite=true
        names.removeAll()
        let replace=Job(a,folder:dir,output:recipe.output,reserved:&names)
        let other=Job(b,folder:dir,output:recipe.output,reserved:&names)
        XCTAssertEqual(replace.target,first.target)
        XCTAssertNotEqual(replace.target,other.target)
        _=try replace.write(image)
        XCTAssertEqual(try Data(contentsOf:first.target),image.data)
        XCTAssertEqual(try Data(contentsOf:next.target),old)
    }
}

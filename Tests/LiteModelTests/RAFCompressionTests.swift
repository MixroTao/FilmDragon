import XCTest
import CoreImage
@testable import FilmCore

final class RAFCompressionTests: XCTestCase {
    // One 768 x 6 tile of zero-valued 14-bit samples. The zero symbol is a
    // single one followed by the current context's number of zero suffix bits.
    // This is synthetic and contains no camera file, EXIF or preview.
    private func fixture(lossy: Bool) -> Data {
        var stream = Data()
        var position = 0
        var sums = [Int](repeating: 256, count: 6), visits = [Int](repeating: 1, count: 6)
        func zero(_ bank: Int) {
            var suffix = 0
            while visits[bank] << suffix < sums[bank] { suffix += 1 }
            while stream.count*8 <= position+suffix { stream.append(0) }
            stream[position/8] |= 128 >> (position%8)
            position += 1 + suffix
            if visits[bank] == 64 { sums[bank] /= 2; visits[bank] /= 2 }
            visits[bank] += 1
        }
        for row in 0..<6 {
            for x in 0..<260 {
                if x < 256 {
                    let n = [[1,1],[1,1],[0,1],[2,1],[2,1],[0,1]][row][x%2]
                    for _ in 0..<n { zero(row%3) }
                }
                if x >= 4 { zero(row%3+3); zero(row%3+3) }
            }
        }
        let payload = 448
        var data = Data(count: payload + 32 + (lossy ? 16 : 0))
        data.append(stream)
        func be(_ at: Int, _ n: Int) {
            var v = UInt32(n).bigEndian
            withUnsafeBytes(of: &v) { data.replaceSubrange(at..<at+4, with: $0) }
        }
        func entry(_ at: Int, _ tag: UInt8, _ value: Int) {
            data.replaceSubrange(at..<at+8, with: [tag,0xf0,tag == 0 ? 13 : 4,0,1,0,0,0])
            var v = UInt32(value).littleEndian
            withUnsafeBytes(of: &v) { data.replaceSubrange(at+8..<at+12, with: $0) }
        }
        data.replaceSubrange(0..<16, with: CameraRAW.rafSignature)
        be(84,148); be(92,148); be(96,44); be(100,192)
        be(104,data.count-192); be(108,lossy ? 3 : 2); be(112,data.count-192)
        be(148,1); be(152,0x01310024)
        let tile: [UInt8] = [1,1,0,1,1,2, 1,1,2,1,1,0, 2,0,1,0,2,1,
                             1,1,2,1,1,0, 1,1,0,1,1,2, 0,2,1,2,0,1]
        data.replaceSubrange(156..<192, with: tile.reversed())
        be(192,0x49492a00); data[196] = 8; data[200] = 1
        entry(202,0,26); data[218] = 5
        entry(220,1,768); entry(232,2,6); entry(244,3,14)
        entry(256,7,256); entry(268,8,data.count-payload)
        let header: [UInt8] = [0x49,0x53,lossy ? 0 : 1,16,14,0,6,3,0,3,0,3,0,1,0,1]
        data.replaceSubrange(payload..<payload+16, with: header)
        be(payload+16,stream.count)
        if lossy { data[payload+32] = 2 }
        return data
    }

    func testExpansionPreservesHeaderAndWritesOnlySensorSamples() throws {
        for lossy in [false,true] {
            let source = fixture(lossy: lossy)
            let expanded = try XCTUnwrap(RAFCompression(source)?.expanded())
            XCTAssertEqual(expanded.count,448+768*6*2)
            XCTAssertEqual(expanded[..<104],source[..<104])
            XCTAssertEqual(expanded[104..<116],Data([0,0,37,0, 0,0,0,0, 0,0,37,0]))
            XCTAssertEqual(expanded[116..<276],source[116..<276])
            XCTAssertEqual(expanded[276..<280],Data([0,36,0,0]))
            XCTAssertEqual(expanded[280..<448],source[280..<448])
            XCTAssertTrue(expanded[448...].allSatisfy { $0 == 0 })
            XCTAssertNil(RAFCompression(expanded))
        }
    }

    func testInvalidDirectoriesAndCorruptStreamsFailClosed() throws {
        let source = fixture(lossy: true)
        for n in [0,16,116,192,448,source.count-1] {
            XCTAssertNil(RAFCompression(source.prefix(n)))
        }
        for offset in [0,92,96,100,104,108,112,148,156,196,210,228,240,252,264,276,448,450,451,452,461,463,464] {
            var malformed = source
            malformed[offset] = 0xff
            XCTAssertNil(RAFCompression(malformed), "offset \(offset)")
        }
        var invalidBits = source
        invalidBits.resetBytes(in: 496..<source.count)
        XCTAssertNil(try XCTUnwrap(RAFCompression(invalidBits)).expanded())
    }

    func testTruncationReportedBeforeNativeDecode() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".rAf")
        defer { try? FileManager.default.removeItem(at: url) }
        try fixture(lossy: false).prefix(448).write(to: url)
        XCTAssertNil(CameraRAW.source(for: url))
        XCTAssertThrowsError(try Renderer.inspect(url)) { error in
            XCTAssertEqual(error.localizedDescription, DragonError("Incomplete RAF. Copy the original file from the camera again.").localizedDescription)
        }
        try Data([0xff,0xd8,0xff,0xd9]).write(to: url)
        XCTAssertThrowsError(try Renderer.inspect(url))
    }

    // On a Mac that natively reads the sample, force the older-system failure
    // after filter construction without changing global decoder settings.
    func testNativePixelFailureRetriesWithSensorData() throws {
        guard let path = ProcessInfo.processInfo.environment["FILMDRAGON_TEST_RAF"] else {
            throw XCTSkip("Set FILMDRAGON_TEST_RAF to a compressed X-Trans original for the Core Image comparison.")
        }
        let url = URL(fileURLWithPath: path)
        var tried = [CameraRAW.Input]()
        let info = try Renderer.inspect(url)
        let engine = try Renderer()
        var settings = Develop()
        settings.decoderVersion = info.decoders?.active
        let expected = try engine.decode(url, develop: settings, maxEdge: 1280)
        let fallback = try CameraRAW.read(url, decoderVersion: settings.decoderVersion) { raw, input -> RawFrame in
            tried.append(input)
            guard input == .expanded else { throw CameraRAW.PixelFailure.missing }
            return try engine.decode(raw, input: input, url: url, develop: settings, maxEdge: 1280)
        }
        XCTAssertEqual(tried, [.file,.hinted,.expanded])
        XCTAssertEqual(fallback.camera?.decoders?.active,settings.decoderVersion)
        XCTAssertEqual(expected.camera?.temperature,fallback.camera?.temperature)
        XCTAssertEqual(expected.camera?.tint,fallback.camera?.tint)
        XCTAssertEqual(expected.camera?.baseline,fallback.camera?.baseline)
        XCTAssertEqual(expected.camera?.previewEV,fallback.camera?.previewEV)
        XCTAssertEqual(expected.width,fallback.width)
        XCTAssertEqual(expected.height,fallback.height)
        let count = expected.width * expected.height * 8
        XCTAssertGreaterThanOrEqual(fallback.linear.length,count)
        if fallback.linear.length >= count {
            XCTAssertEqual(memcmp(expected.linear.contents(), fallback.linear.contents(), count),0)
        }
        // Auto may switch decoder versions, but only after the default and
        // the explicit type hint have both failed.
        if let other = info.decoders?.supported.first(where: { $0 != settings.decoderVersion }) {
            tried.removeAll()
            let result = try CameraRAW.read(url, decoderVersion: nil) { raw, input -> String in
                tried.append(input)
                guard input == .hinted, raw.decoderVersion.rawValue == other else {
                    throw CameraRAW.PixelFailure.empty
                }
                return raw.decoderVersion.rawValue
            }
            XCTAssertEqual(result,other)
            XCTAssertEqual(tried.first,.file)
            XCTAssertFalse(tried.contains(.expanded))
        }
        tried.removeAll()
        XCTAssertThrowsError(try CameraRAW.read(url, decoderVersion: nil) { _, input -> Void in
            tried.append(input)
            throw DragonError("Processing error")
        })
        XCTAssertEqual(tried, [.file])
    }
}

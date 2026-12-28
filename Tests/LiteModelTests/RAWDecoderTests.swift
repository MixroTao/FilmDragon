import XCTest
@testable import FilmCore

final class RAWDecoderTests: XCTestCase {
    private func decoder(_ model:String,make:String="Sigma",system:String="8",
                         supported:[String]=["8","8.dng","9"],request:String?=nil) -> RAWDecoderInfo {
        RAWDecoderInfo(make:make,model:model,system:system,supported:supported,requested:request)
    }

    func testOnlyFP2PrefersDNG() {
        for model in ["Sigma FP2", "SIGMA fp2 ", "fp2", " Sigma  FP 2 "] {
            XCTAssertEqual(decoder(model,system:"9").active,"8.dng")
        }
        XCTAssertEqual(decoder("Sigma FP2",make:"").active,"8.dng")
        for model in ["SIGMA fp", "SIGMA fp L", "Sigma FP20", "Sigma FP2 II", ""] {
            XCTAssertEqual(decoder(model).active,"8")
        }
        XCTAssertEqual(decoder("FP2",make:"Other").active,"8")
        XCTAssertEqual(decoder("Sigma FP2",supported:["7","8"]).active,"8")
        XCTAssertEqual(decoder("Sigma FP2",supported:[]).active,"8")
    }

    func testVersionOverrideAndUnsupportedGrade() {
        let manual=decoder("Sigma FP2",request:"8")
        XCTAssertEqual(manual.automatic,"8.dng")
        XCTAssertEqual(manual.active,"8")
        XCTAssertEqual(decoder("Sigma FP2",request:"7").active,"8.dng")
        XCTAssertEqual(decoder("Sigma fp",request:"8.dng").active,"8.dng")
        XCTAssertEqual(decoder("EOS",make:"Canon",supported:["7","8"],request:"8.dng").active,"8")
        XCTAssertEqual(decoder("iPhone",make:"Apple",system:"8.dng",supported:["8.dng"],request:"8").active,"8.dng")
    }

    func testDecoderInvalidatesCachedPixelsAndPreservesRecovery() {
        var d=Develop()
        XCTAssertNil(d.decoderVersion)
        let initial=d.decodeSettings
        d.decoderVersion="8"
        XCTAssertNotEqual(initial,d.decodeSettings)
        XCTAssertTrue(d.decodeSettings.recoverHighlights)
        d.recoverHighlights=false
        d.decoderVersion="8.dng"
        XCTAssertFalse(d.decodeSettings.recoverHighlights)
        XCTAssertEqual(d.decodeSettings.decoderVersion,"8.dng")
    }
}

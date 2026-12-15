import Foundation

private extension Data {
    mutating func word(_ v: Int) {
        append(UInt8(truncatingIfNeeded:v >> 8))
        append(UInt8(truncatingIfNeeded:v))
    }
    mutating func number(_ v: Int) {
        word(v >> 16)
        word(v)
    }
    mutating func fraction(_ f: Float, unsigned: Bool = false) {
        let limit = Double(unsigned ? UInt32.max : UInt32(Int32.max))
        let scale = Int(Swift.min(1000000000,limit/Swift.max(1,abs(Double(f)))))
        number(Int((Double(f)*Double(scale)).rounded()))
        number(scale)
    }
}

struct GainInfo {
    let low, high, gamma, headroom: Float
    let threeChannels: Bool
    static let offset: Float = 1/1024
}

/// ISO 21496-1 plus legacy Ultra HDR v1.1. All offsets and lengths are counted
/// from encoded bytes. The JPEG entropy streams are never decoded for muxing.
enum Container {
    private static let iso = Data("urn:iso:std:iso:ts:21496:-1\0".utf8)
    private static let xmp = Data("http://ns.adobe.com/xap/1.0/\0".utf8)
    private static let soi = Data([0xff,0xd8])

    private static func marker(_ code: UInt8, _ payload: Data) -> Data {
        precondition(payload.count <= 65533)
        var d = Data([0xff,code])
        d.word(payload.count+2)
        d.append(payload)
        return d
    }

    private static func metadata(_ g: GainInfo?) -> Data {
        var d = iso
        d.number(0) // minimum and writer versions
        if let g {
            d.append(g.threeChannels ? 0xc0 : 0x40) // SDR base, use base gamut
            d.fraction(0)
            d.fraction(g.headroom)
            for _ in 0..<(g.threeChannels ? 3:1) {
                d.fraction(g.low)
                d.fraction(g.high)
                d.fraction(g.gamma,unsigned:true)
                d.fraction(GainInfo.offset)
                d.fraction(GainInfo.offset)
            }
        }
        return marker(0xe2,d)
    }

    private static func packet(_ body: String) -> Data {
        let xml = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:hdrgm="http://ns.adobe.com/hdr-gain-map/1.0/" hdrgm:Version="1.0" \(body)
        </rdf:RDF></x:xmpmeta>
        """
        return marker(0xe1,xmp + Data(xml.utf8))
    }

    private static func mpf(primary: Int, secondary: Int, tiff: Int) -> Data {
        var d = Data("MPF\0MM".utf8)
        d.word(42)
        d.number(8)
        d.word(3)
        for (id, kind, count, value) in [(0xb000,7,4,0x30313030),(0xb001,4,1,2),(0xb002,7,32,50)] {
            d.word(id)
            d.word(kind)
            d.number(count)
            d.number(value)
        }
        d.number(0)
        for v in [0x030000,primary,0,0,0,secondary,primary-tiff,0] { d.number(v) }
        return marker(0xe2,d)
    }

    static func mux(primary: Data, secondary: Data, gain g: GainInfo) throws -> Data {
        guard primary.starts(with:soi), secondary.starts(with:soi),
              primary.count+secondary.count < Int(UInt32.max)-8192
        else { throw DragonError("Cannot embed the JPEG gain map.") }
        let tags = packet("""
        hdrgm:GainMapMin="\(g.low)" hdrgm:GainMapMax="\(g.high)" hdrgm:Gamma="\(g.gamma)"
        hdrgm:OffsetSDR="\(GainInfo.offset)" hdrgm:OffsetHDR="\(GainInfo.offset)"
        hdrgm:HDRCapacityMin="0" hdrgm:HDRCapacityMax="\(g.headroom)" hdrgm:BaseRenditionIsHDR="False"/>
        """) + metadata(g)
        let secondSize = secondary.count + tags.count
        let directory = packet("""
        xmlns:Container="http://ns.google.com/photos/1.0/container/"
        xmlns:Item="http://ns.google.com/photos/1.0/container/item/">
        <Container:Directory><rdf:Seq>
        <rdf:li rdf:parseType="Resource"><Container:Item Item:Semantic="Primary" Item:Mime="image/jpeg"/></rdf:li>
        <rdf:li rdf:parseType="Resource"><Container:Item Item:Semantic="GainMap" Item:Mime="image/jpeg" Item:Length="\(secondSize)"/></rdf:li>
        </rdf:Seq></Container:Directory></rdf:Description>
        """) + metadata(nil)
        let mpLength = 90
        let firstSize = primary.count+directory.count+mpLength
        let index = mpf(primary:firstSize,secondary:secondSize,tiff:2+directory.count+8)
        var file = Data(capacity:firstSize+secondSize)
        file.append(soi)
        file.append(directory)
        file.append(index)
        file.append(primary.dropFirst(2))
        file.append(soi)
        file.append(tags)
        file.append(secondary.dropFirst(2))
        guard index.count==mpLength, file.count==firstSize+secondSize else {
            throw DragonError("JPEG index length mismatch.")
        }
        return file
    }
}

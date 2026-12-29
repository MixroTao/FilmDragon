import Foundation

/// Apple RAW can apply Canon's peripheral illumination data even when its
/// switch for lens corrections is unavailable. Locate the still's CTMD sample
/// through its own track, never by searching compressed image bytes.
enum CanonLensMetadata {
    static func hasIllumination(_ url: URL) -> Bool {
        guard url.isFileURL, url.pathExtension.lowercased() == "cr3",
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return false }
        return hasIllumination(in: data)
    }

    static func hasIllumination(in data: Data) -> Bool {
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func be32(_ i: Int) -> Int {
                Int(UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self)))
            }
            func le16(_ i: Int) -> Int {
                Int(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt16.self)))
            }
            func tag(_ i: Int) -> String {
                String(decoding: bytes[i..<(i+4)], as: UTF8.self)
            }
            // Walk only the levels needed for a single-frame CR3. Each box
            // must fit in its parent, including an optional 64-bit length.
            var budget = 512
            func boxes(_ parent: Range<Int>, _ type: String) -> [Range<Int>] {
                var result = [Range<Int>]()
                var i = parent.lowerBound
                while i < parent.upperBound {
                    let remaining = parent.upperBound - i
                    guard remaining >= 8, budget > 0 else { return [] }
                    budget -= 1
                    var header = 8, length = be32(i)
                    if length == 1 {
                        guard remaining >= 16, be32(i+8) == 0 else { return [] }
                        header = 16
                        length = be32(i+12)
                    } else if length == 0 { length = remaining }
                    guard length >= header, length <= remaining else { return [] }
                    if tag(i+4) == type { result.append((i+header)..<(i+length)) }
                    i += length
                }
                return result
            }

            let file = 0..<bytes.count
            guard bytes.count >= 12, tag(4) == "ftyp", tag(8) == "crx ",
                  let movie = boxes(file,"moov").first else { return false }
            let media = boxes(file,"mdat")
            for track in boxes(movie,"trak") {
                guard let mdia = boxes(track,"mdia").first,
                      let minf = boxes(mdia,"minf").first,
                      let table = boxes(minf,"stbl").first,
                      let desc = boxes(table,"stsd").first, desc.count >= 16,
                      be32(desc.lowerBound+4) == 1, tag(desc.lowerBound+12) == "CTMD",
                      let sizes = boxes(table,"stsz").first, sizes.count >= 12,
                      be32(sizes.lowerBound+8) == 1 else { continue }

                var count = be32(sizes.lowerBound+4)
                if count == 0, sizes.count >= 16 { count = be32(sizes.lowerBound+12) }
                let start: Int
                if let offsets = boxes(table,"co64").first, offsets.count >= 16,
                   be32(offsets.lowerBound+4) == 1, be32(offsets.lowerBound+8) == 0 {
                    start = be32(offsets.lowerBound+12)
                } else if let offsets = boxes(table,"stco").first, offsets.count >= 12,
                          be32(offsets.lowerBound+4) == 1 {
                    start = be32(offsets.lowerBound+8)
                } else { continue }
                let end = start+count
                guard (340...4_194_304).contains(count),
                      media.contains(where: { $0.contains(start) && end <= $0.upperBound }) else { continue }

                var i = start
                while end-i >= 12 {
                    let length = Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self)))
                    guard length >= 12, length <= end-i else { return false }
                    if le16(i+4) == 14, length == 340 {
                        // Type 14: 12-byte header, three point counts, then
                        // seven slots of 23 UInt16s. Use only the first pair.
                        let base = i+12
                        let n = le16(base)
                        guard (2...23).contains(n), le16(base+6) == 8191,
                              le16(base+52) == 0 else { return false }
                        var last = 0, nontrivial = false
                        for k in 1..<n {
                            let light = le16(base+6+2*k), radius = le16(base+52+2*k)
                            guard light > 0, radius > last else { return false }
                            last = radius
                            if light != 8191 { nontrivial = true }
                        }
                        return nontrivial
                    }
                    i += length
                }
            }
            return false
        }
    }
}

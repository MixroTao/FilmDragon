import Foundation

/// Apple RAW can apply Canon's peripheral illumination data even when its
/// switch for lens corrections is unavailable. Locate the still's CTMD sample
/// through its own track, never by searching compressed image bytes.
struct CanonLensMetadata: Sendable {
    struct Curve: Sendable {
        // Coordinates are CTMD radii, values are relative to the optical centre.
        let points: [SIMD2<Float>]

        func value(at radius: Float) -> Float {
            guard let next = points.firstIndex(where: { $0.x >= radius }) else { return points.last!.y }
            if next == 0 { return points[0].y }
            let a = points[next-1], b = points[next]
            return a.y + (b.y-a.y) * ((radius-a.x)/(b.x-a.x))
        }
    }

    struct Warp: Sendable {
        private let reciprocal: Curve

        init?(_ curve: Curve, halfDiagonal: Float, shortSide: Float) {
            guard halfDiagonal.isFinite, halfDiagonal > 0, shortSide > 0, shortSide <= halfDiagonal,
                  let end = curve.points.last, end.x >= halfDiagonal else { return nil }
            // A point on the perimeter must land inside the source. Since the
            // radial map is increasing, check the two limits and every knot.
            var peak = max(1, curve.value(at: shortSide), curve.value(at: halfDiagonal))
            for p in curve.points where p.x > shortSide && p.x < halfDiagonal {
                peak = max(peak,p.y)
            }
            // The camera tabulates c at source radius s, with d = s/c(s).
            // On each linear segment of c, 1/c is linear in d. Invert the
            // knots once, including the minimum crop for pincushion lenses.
            reciprocal = Curve(points: curve.points.map {
                SIMD2($0.x * peak / ($0.y * halfDiagonal), peak / $0.y)
            })
        }

        func factor(at radius: Float) -> Float { 1 / reciprocal.value(at: radius) }
    }

    let illumination: Curve?
    let distortion: Curve?

    static func read(_ url: URL) -> Self? {
        guard url.isFileURL, url.pathExtension.lowercased() == "cr3",
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return read(in: data)
    }

    static func read(in data: Data) -> Self? {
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
                  let movie = boxes(file,"moov").first else { return nil }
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
                    guard length >= 12, length <= end-i else { return nil }
                    if le16(i+4) == 14, length == 340 {
                        // Three independent counts, seven slots of 23 words.
                        // The two colour curves are not geometry calibrations.
                        func word(_ k: Int) -> Int { le16(i+12+2*k) }
                        func curve(count: Int, values: Int, radii: Int, unity: Int) -> Curve? {
                            guard (2...23).contains(count), word(values) == unity,
                                  word(radii) == 0 else { return nil }
                            var points = [SIMD2<Float>(0,1)]
                            for k in 1..<count {
                                let radius = Float(word(radii+k)), value = Float(word(values+k))/Float(unity)
                                let last = points[k-1]
                                guard value > 0, radius > last.x else { return nil }
                                if values == 118 {
                                    guard (0.5...1.5).contains(value),
                                          radius/value > last.x/last.y else { return nil }
                                }
                                points.append(SIMD2(radius,value))
                            }
                            return points.contains(where: { $0.y != 1 }) ? Curve(points:points) : nil
                        }
                        return Self(illumination:curve(count:word(0),values:3,radii:26,unity:8191),
                                    distortion:curve(count:word(2),values:118,radii:141,unity:16384))
                    }
                    i += length
                }
            }
            return nil
        }
    }
}

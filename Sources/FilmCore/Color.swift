import Foundation
import simd

/// ACES 2 outputs BT.2020 PQ. The working image and gain ratios use linear values.
/// 1 unit in the working image corresponds to HDR reference white at 203 cd/m².
public enum ColorMath {
    // Invert BT.2100's reference PQ OOTF at the chosen diffuse white.
    // RAW values are relative to that white, not to the 10000 nit PQ limit.
    static let sceneWhite: Float = {
        let e709 = powf(referenceWhite / 100, 1 / 2.4)
        return powf((e709 + 0.099) / 1.099, 1 / 0.45) / 59.5208
    }()
    public static func pq(_ relative: Float) -> Float {
        let p = powf(min(1, max(0, relative / maxSignal)), 2610 / 16384)
        return powf((0.8359375 + 18.8515625*p) / (1 + 18.6875*p), 78.84375)
    }
    public static func fromPQ(_ code: Float) -> Float {
        let p = powf(min(1, max(0, code)), 1/78.84375)
        return powf(max(p - 0.8359375, 0) / (18.8515625 - 18.6875*p), 16384/2610) * maxSignal
    }
    static let recToAP1 = matrix([0.97489498,0.01959911,0.00550591], [0.00217956,0.99553547,0.00228497], [0.00479724,0.02453202,0.97067074])
    static let ap1ToP3 = matrix([1.37921413,-0.30886414,-0.07034998], [-0.06933486,1.08229675,-0.01296189], [-0.00215901,-0.04545932,1.04761833])
    static let recToP3 = matrix([1.34357825,-0.28217967,-0.06139858], [-0.06529745,1.07578792,-0.01049046], [0.00282179,-0.01959849,1.01677671])
    static let threshold: RGB = [0.815,0.803,0.880]
    static let slope: RGB = {
        let width = RGB(1.147,1.264,1.312) - threshold
        return width / pow(pow(width / (1 - threshold), RGB(repeating: 1.2)) - 1, RGB(repeating: 1/1.2))
    }()

    // Linear Display P3, after ACES reference gamut compression. Constrain
    // negative excursions before PQ encoding, then roll off highlight chroma
    // at fixed luminance. The parametric Metal path uses the same equations.
    private static func displayChroma(_ rgb:RGB) -> RGB {
        let y=dot(rgb,RGB(0.22897456,0.69173852,0.07928691))
        guard y>0 else { return .zero }
        let distance=y+(-rgb).maxChannel
        var color=rgb
        if distance>0.90*y {
            let excess=distance-0.90*y
            let mapped=0.90*y+0.10*y*excess/(0.10*y+excess)
            color=y+(rgb-y)*(mapped/distance)
        }
        let saturation=1+(-color).maxChannel/color.maxChannel
        let t=min(1,max(0,(saturation-0.35)/0.55))
        let weight=0.46*t*t*(3-2*t)*y/(y+0.5)
        return color+(y-color)*weight
    }

    static func p3(_ input: RGB, _ gamut: Gamut) -> RGB {
        let rgb = simd_min(input.positive, RGB(repeating:maxSignal))
        let result: RGB
        if gamut == .clip {
            result = recToP3 * rgb
        } else {
            let scene = recToAP1 * rgb
            let a = scene.maxChannel
            guard a > 0 else { return .zero }
            let d = (a - scene) / a
            let delta = (d - threshold).positive
            let factor = pow(1 + pow(delta / slope, RGB(repeating:1.2)), RGB(repeating:1/1.2))
            result = displayChroma(ap1ToP3 * (scene + a * (delta - delta / factor)))
        }
        return simd_min(result.positive, RGB(repeating:maxSignal))
    }
}

/// Shader and scalar fallback share these coefficients, including the App-0 branch.
struct BaseCurve {
    let white: Float
    let type: Tone
    let c2: Float
    let c3: Float
    let gray: Bool
    let mono: Bool
    init(_ o: Output) {
        let dst = o.pass == .three ? referenceWhite : o.white
        let src = o.peak
        white = dst
        type = o.pass == .three ? .reinhard : (o.tone == .rcm && src <= dst ? .clip : o.tone)
        let x = min(0.95*src, 0.6*dst, max(o.adaptation, 0.1))
        let y = min(3*sqrtf(x),0.95*dst)
        c3 = (y/x - dst/src) * 100 / (dst-y)
        c2 = y/x + c3*y/100
        gray = o.grayBase
        mono = o.mono
    }
    func encoded(_ hdr: RGB) -> RGB {
        let mx = hdr.maxChannel
        guard mx > 0 else { return .zero }
        let input = mx * referenceWhite / white
        let s: Float
        switch type {
        case .reinhard:
            let h = 10000 / white
            s = input * (1 + input/(h*h)) / (1+input)
        case .clip:
            s = min(input, 1)
        case .rcm:
            s = c2 * input / (1 + c3 * mx * (referenceWhite / 100))
        }
        var v = (hdr * ((mono ? min(1,s) : s) / mx)).unit
        if gray { v = RGB(repeating: dot(v, [0.2126,0.7152,0.0722])) }
        return pow(v, RGB(repeating: 1/2.2))
    }
}

/// Red varies fastest. Four samples on the tetrahedron containing the point.
/// The diagonal interpolation is especially important on neutral ramps.
struct Cube {
    let side: Int
    let entries: [RGB]

    init(side: Int, generator: @escaping (RGB) -> RGB) {
        self.side = side
        entries = Array(unsafeUninitializedCapacity: side*side*side) { store, count in
            let dest = store.baseAddress!
            DispatchQueue.concurrentPerform(iterations: side) { z in
                for y in 0..<side {
                    for x in 0..<side {
                        let p = RGB(Float(x),Float(y),Float(z)) / Float(side-1)
                        dest[(z*side+y)*side+x] = generator(p)
                    }
                }
            }
            count = side*side*side
        }
    }
    init(acesPeak: Int) throws {
        let url = Assets.directory.appendingPathComponent("ACES2-\(acesPeak).rgb16f")
        let data = try Data(contentsOf:url)
        let n = 65*65*65
        guard data.count == 6*n else { throw DragonError("The ACES 2 reference table is incomplete.") }
        side = 65
        entries = data.withUnsafeBytes { raw in
            let p = raw.bindMemory(to:UInt16.self)
            return (0..<n).map { i in RGB(HalfBits.read(p[3*i]), HalfBits.read(p[3*i+1]), HalfBits.read(p[3*i+2])) }
        }
    }
    func at(_ value: RGB) -> RGB {
        let p = value.unit * Float(side-1)
        let base = simd_min(floor(p), RGB(repeating:Float(side-2)))
        let f = p - base
        let i = Int(base.x) + side * (Int(base.y) + side*Int(base.z))
        var a = (f.x,1), b = (f.y,side), c = (f.z,side*side)
        if a.0 < b.0 { swap(&a,&b) }
        if b.0 < c.0 { swap(&b,&c) }
        if a.0 < b.0 { swap(&a,&b) }
        let v0 = entries[i] * (1-a.0)
        let v1 = entries[i+a.1] * (a.0-b.0)
        let v2 = entries[i+a.1+b.1] * (b.0-c.0)
        return v0 + v1 + v2 + entries[i+1+side+side*side] * c.0
    }
}

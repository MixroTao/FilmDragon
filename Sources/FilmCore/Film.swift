import Foundation
import simd

public struct Stock: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let negative: Bool
    public var monochrome: Bool { id == Self.silverPush.id }

    public static let silverPush=Stock(id:"filmdragon_silver_push",name:"Silver Push",negative:true)
    public static let catalog = ColorStock.catalog.map {
        Stock(id:$0.id,name:$0.name,negative:$0.negative)
    } + [silverPush]
}

// Only the color stocks require measured spectral and dye tables.
struct ColorStock: Decodable {
    let id: String
    let name: String
    let negative: Bool
    let camera: [RGB]
    let sensorIndex: Int
    let sensorGray: RGB
    let minimum, maximum: Float
    let curves, dyes, weights, scanMatrix: [RGB]

    static let catalog: [ColorStock] = {
        guard let data = try? Data(contentsOf:Assets.directory.appendingPathComponent("Stocks.json")),
              let list = try? JSONDecoder().decode([ColorStock].self, from:data) else { return [] }
        return list.filter { $0.curves.count == 256 && $0.dyes.count == 81 && $0.weights.count == 81 &&
            $0.camera.count == 3 && $0.scanMatrix.count == 3 && $0.maximum > $0.minimum }
    }()

    /// The APD weights already include film base transmission and D-min normalization.
    /// Reversal stock weights include D50 and the CIE standard observer instead.
    func measure(_ density: RGB) -> RGB {
        var light = RGB.zero
        for i in 0..<81 {
            light += weights[i] * exp2f(-3.321928095 * dot(density,dyes[i]))
        }
        if negative { return -log10(simd_max(light, RGB(repeating:1e-10))) }
        return simd_float3x3(rows:scanMatrix) * light
    }
}

public enum Academy {
    static let toCID = matrix([0.75573,0.22197,0.02230], [0.05901,0.96928,-0.02829], [0.16134,0.07406,0.76460])
    static let toACES = matrix([0.72286,0.12630,0.15084], [0.11923,0.76418,0.11659], [0.01427,0.08213,0.90359])
    static let to2020 = matrix([1.49040952,-0.26617092,-0.22423860], [-0.08016750,1.18216712,-0.10199962], [0.00322763,-0.03477648,1.03154884])

    /// ST 2065-3 Eq. 2. Floating intermediate keeps code values above 1023
    /// unless the user asks to simulate a quantised 10-bit interchange file.
    public static func adx10(_ relativeAPD: SIMD3<Float>, strict: Bool) -> SIMD3<Float> {
        let code = relativeAPD * RGB(1,0.92,0.95) * 500 + 95
        return strict ? simd_clamp(floor(code + 0.5),.zero,RGB(repeating:1023)) : code
    }
    static let x: [Float] = [-0.19,0.01,0.028,0.054,0.095,0.145,0.22,0.30,0.4,0.5,0.6]
    static let y: [Float] = [-6,-2.721718645,-2.521718645,-2.321718645,-2.121718645,-1.921718645,
                             -1.721718645,-1.521718645,-1.321718645,-1.121718645,-0.926545677]
    static func unbuild(_ d: Float) -> Float {
        if d >= 0.6 { return 0.18 * powf(10,(d-0.7) / 0.55) }
        var i = 1
        while i < 10 && x[i] < d { i += 1 }
        return powf(10, y[i-1] + (d-x[i-1]) * (y[i]-y[i-1]) / (x[i]-x[i-1]))
    }
    public static func decode(_ code: SIMD3<Float>) -> SIMD3<Float> {
        let cid = toCID * ((code - 95) / 500)
        return toACES * cid.applying(unbuild)
    }
    public static func output(_ ap0: SIMD3<Float>, peak: Int) throws -> SIMD3<Float> {
        let table = try Cube(acesPeak:peak)
        return table.at(log2(1 + ap0.positive*1024)/18).applying(ColorMath.fromPQ)
    }
}

/// The two sets of samples implement one coupled development response.
/// DIR inhibitors change the effective exposure, with an inverse calibration
/// of the stock curves so neutral tones retain the measured characteristic.
struct Emulsion {
    let camera: simd_float3x3
    let minimum: Float
    let indexScale: Float
    let curves: [RGB]
    let scan: Cube
    let sensor: [RGB]
    let inhibitor: simd_float3x3
    let negative: Bool
    let neutralGains: [RGB]
    // log10(scene Y / 0.184) covers both ends of the exposure curves,
    // including sensor offsets and development inhibition at saturation.
    static let firstExposure: Float = -4
    static let samplesPerDecade: Float = 256

    private static func couplers(_ stock:ColorStock) -> simd_float3x3 {
        if stock.negative {
            return matrix([0.336,0.353,0.302],[0.154,0.319,0.353],[0.168,0.226,0.273])
        }
        let scale: Float = stock.id=="fujifilm_velvia_100" ? 0.9 : (stock.id=="fujifilm_provia_100f" ? 1.3:1)
        return matrix([0.12,0.12,0.06],[0.08,0.08,0.06],[0.06,0.06,0.06])*scale
    }

    private static func calibrated(_ stock: ColorStock, maxima: RGB, coupling:simd_float3x3, scale:Float) -> [RGB] {
        let native=stock.curves
        let positions = native.enumerated().map { i,v -> RGB in
            let inhibition = coupling.transpose * (stock.negative ? v:maxima-v)
            return RGB(repeating:Float(i)) - inhibition * scale
        }
        var out=native
        for c in 0...2 {
            var hi=1
            for i in 0...255 {
                while hi<255 && positions[hi][c]<Float(i) { hi+=1 }
                let lo=hi-1
                let fraction=(Float(i)-positions[lo][c])/max(1e-7,positions[hi][c]-positions[lo][c])
                out[i][c]=native[lo][c]+min(1,max(0,fraction))*(native[hi][c]-native[lo][c])
            }
        }
        return out
    }

    private static func sample(_ x: RGB, _ values:[RGB]) -> RGB {
        let ix=simd_clamp(x,.zero,RGB(repeating:255))
        var result=RGB.zero
        for i in 0...2 {
            let k=min(254,Int(ix[i]))
            result[i]=values[k][i]+(values[k+1][i]-values[k][i])*(ix[i]-Float(k))
        }
        return result
    }

    /// Scan a neutral ramp through the same two stages of DIR development
    /// as formDyes. The sensor table is linear along a fixed chromaticity.
    /// Each entry corrects channel ratios before the output transform.
    private static func balance(_ stock: ColorStock, _ scan: Cube, _ adjusted: [RGB],
                                _ maxima: RGB, _ coupling: simd_float3x3, _ scale: Float,
                                strict: Bool) -> [RGB] {
        let mid = (log10(stock.sensorGray) - stock.minimum) * scale
        func reference(_ logExposure: Float) -> RGB {
            let index = mid + logExposure * scale
            let first = sample(index,stock.curves)
            let inhibition = coupling.transpose * (stock.negative ? first : maxima-first)
            let dyes = sample(index-inhibition*scale,adjusted)
            let measured = scan.at(dyes/maxima)
            return stock.negative ? Academy.decode(Academy.adx10(measured,strict:strict)) : measured
        }

        // Keep the previous neutral exposure response. Its middle-gray gains
        // define the negative's luminance, while reversal uses the D50 scan.
        let gray = reference(0)
        let anchor = stock.negative ? RGB(repeating:gray.y)/gray : .one
        let luma: RGB = [0.26270021,0.67799807,0.05930172]
        let count = Int((6 - firstExposure) * samplesPerDecade)
        return (0...count).map { i in
            let sample = reference(firstExposure + Float(i)/samplesPerDecade)
            let rec2020 = stock.negative ? Academy.to2020 * (sample*anchor) : sample
            let y = dot(rec2020,luma)
            return RGB(repeating:y) / simd_max(sample,RGB(repeating:1e-10))
        }
    }

    init(_ film: Film) throws {
        guard let stock = ColorStock.catalog.first(where: { $0.id == film.stockID })
        else { throw DragonError("Could not load the selected film stock.") }
        let data=try Data(contentsOf:Assets.directory.appendingPathComponent("Spectral.rgb16f"),options:.mappedIfSafe)
        let count=192*192
        let start=stock.sensorIndex*count*3
        guard start>=0,(start+count*3)*2<=data.count else { throw DragonError("Could not load the selected film stock.") }
        sensor=data.withUnsafeBytes { raw in
            let p=raw.bindMemory(to:UInt16.self)
            return (0..<count).map { index -> RGB in
                let i=start+3*index
                return RGB(HalfBits.read(p[i]),HalfBits.read(p[i+1]),HalfBits.read(p[i+2]))
            }
        }
        camera=simd_float3x3(rows:stock.camera)
        negative=stock.negative
        minimum=stock.minimum
        indexScale=255/(stock.maximum-stock.minimum)
        let maxima=stock.curves.reduce(RGB.zero,simd_max)
        let coupling=Self.couplers(stock)
        inhibitor=simd_float3x3(columns: (coupling[0]*maxima,coupling[1]*maxima,coupling[2]*maxima))
        let adjusted=Self.calibrated(stock,maxima:maxima,coupling:coupling,scale:indexScale)
        curves=(stock.curves+adjusted).map { $0 / maxima }

        // Separate density measurement from ADX quantization and the output transform.
        // This avoids a 10-bit ceiling on the floating point path.
        scan=Cube(side:49) { p in stock.measure(p*maxima) }
        neutralGains = film.neutralBalance
            ? Self.balance(stock,scan,adjusted,maxima,coupling,indexScale,strict:film.strictADX)
            : []
    }
}

public extension Stock {
    // Use nominal speed even for pushed Portra. Silver Push has no rated speed.
    private var speed:Int {
        switch id {
        case "kodak_vision3_50d": return 50
        case "kodak_kodachrome_64": return 64
        case "fujifilm_provia_100f", "fujifilm_velvia_100", "kodak_ektachrome_100", "kodak_ektar_100": return 100
        case "kodak_portra_160": return 160
        case "fujifilm_c200", "kodak_gold_200", "kodak_verita_200d", "kodak_vision3_200t": return 200
        case "kodak_vision3_250d": return 250
        case "fujifilm_pro_400h", "fujifilm_xtra_400", "kodak_portra_400", "kodak_ultramax_400": return 400
        case "kodak_vision3_500t": return 500
        case "kodak_portra_800", "kodak_portra_800_push1", "kodak_portra_800_push2": return 800
        default: return .max
        }
    }
    var brand:String { String(id.prefix { $0 != "_" }) }
    private var series:String { id.split(separator:"_").prefix(2).joined(separator:"_") }

    static let menuOrder:[Stock] = {
        let brands=["fujifilm","kodak"]
        // Place each series at its lowest rated speed, then order the stocks within it.
        let lowest=Dictionary(catalog.map { ($0.series,$0.speed) },uniquingKeysWith:min)
        func key(_ stock:Stock) -> (Int,String,Int,String,Int,String) {
            let brand=stock.brand, series=stock.series
            return (brands.firstIndex(of:brand) ?? brands.count,brand,
                    lowest[series] ?? stock.speed,series,stock.speed,stock.id)
        }
        return catalog.sorted { key($0)<key($1) }
    }()
}

public extension FilmFormat {
    var title:String {
        switch self {
        case .super8: return "Super8mm"
        case .super16: return "Super16mm"
        case .super35: return "Super35mm"
        case .vistaVision: return "VistaVision"
        case .imax: return "IMAX"
        }
    }
}

import Foundation
import Metal

/// A radial approximation to the published small-signal response of the
/// emulsion. See Docs/FilmMTF.md for chart references and substitutions.
struct FilmMTF {
    // Frequencies in cycles per mm. Each series stops at its chart endpoint.
    private static let frequencies:[Float] = [0,2.5,5,10,15,20,30,40,50,60,70,80,100]

    // Approximate percent response. For separate R/G/B plots use a single
    // P3 luminance-weighted response, so gray edges cannot acquire a tint.
    private static func samples(_ id:String) throws -> [Float] {
        switch id {
        case "kodak_vision3_50d":  return [100,102, 98,100, 97, 85, 61, 47, 37, 29, 22, 17]
        case "kodak_vision3_200t": return [100,100,101,105,103,100, 83, 64, 51, 43, 37, 32]
        case "kodak_vision3_250d": return [100,102,100,101,100, 91, 73, 58, 47, 41, 36, 32]
        case "kodak_vision3_500t": return [100,104,104,103,103, 98, 80, 64, 52, 43, 35, 31]
        case "kodak_verita_200d":  return [100, 94, 94, 94, 92, 83, 68, 51, 38, 28, 21, 16]
        case "kodak_ektachrome_100":return [100, 99, 95, 89, 80, 78, 60, 44, 34, 28, 22, 17]
        case "kodak_kodachrome_64":return [100,109,116,121,106, 91, 67, 45, 31, 21, 15, 11]
        case "kodak_ektar_100":    return [100,107,112,117,112,105, 76, 61, 47, 38, 31, 25]
        case "kodak_portra_160","kodak_gold_200":
            return [100,105,104,112,114,106, 83, 69, 59, 49, 41, 35]
        case "kodak_portra_400","kodak_ultramax_400":
            return [100,105,108,113,112,106, 83, 69, 57, 46, 39, 35]
        case "kodak_portra_800","kodak_portra_800_push1","kodak_portra_800_push2":
            return [100,109,113,117,112,104, 82, 65, 52, 40, 34, 31]
        case "fujifilm_c200":       return [100,118,118,115,109,100, 83, 69, 58, 48, 40, 33, 23]
        case "fujifilm_pro_400h":   return [100,111,111,106, 98, 90, 75, 63, 53, 45, 38, 32, 23]
        case "fujifilm_xtra_400":   return [100,118,118,115,108,100, 83, 70, 59, 50, 42, 35, 24]
        case "fujifilm_provia_100f":return [100,118,118,115,107, 95, 73, 51, 36, 26]
        case "fujifilm_velvia_100": return [100,108,109,107, 97, 86, 68, 55, 47, 40, 36, 32, 26]
        case Stock.silverPush.id:   return [100,106,109,110,108,104, 92, 74, 56, 40, 26]
        default: throw DragonError("Could not load the selected film stock.")
        }
    }

    let taps:[SIMD3<Float>]
    let sign:Float

    init(stockID:String, longEdge:Int, formatMM:Float) throws {
        let chart=try Self.samples(stockID)
        func response(_ f:Float) -> Float {
            let x=Self.frequencies
            for j in 1..<chart.count where f <= x[j] {
                let t=(f-x[j-1])/(x[j]-x[j-1])
                return (chart[j-1]+t*(chart[j]-chart[j-1]))*0.01
            }
            // Continue the rolloff beyond the last point, without a hard cut.
            let i=chart.count-1
            return chart[i]*0.01*expf(-2*(f/x[i]-1))
        }

        let nyquist=Float(longEdge)/(2*formatMM)
        let n=min(96,max(3,Int(ceilf(nyquist/4))))
        let f=(0...n).map { Float($0)*nyquist/Float(n) }
        let axis=f.map(response)
        // A(x)A(y) matches the axes. Retain a second separable term from the
        // strongest diagonal residual to avoid boosting diagonal detail twice.
        let residual=f.indices.map { response(sqrtf(2)*f[$0])-axis[$0]*axis[$0] }
        let k=residual.indices.max { abs(residual[$0]) < abs(residual[$1]) }!
        sign=residual[k]<0 ? -1:1
        let norm=sqrtf(abs(residual[k]))
        let spectrum=f.indices.map { j -> SIMD2<Float> in
            let r=response(hypotf(f[k],f[j]))-axis[k]*axis[j]
            return .init(axis[j],norm>0.001 ? r/norm:0)
        }
        // Inverse real even DFT (DCT-I). A sums to one and the correction
        // sums to zero. The shader accumulates differences from the center.
        var coefficients=[SIMD2<Float>]()
        for i in 1...n {
            var v=(spectrum[0]+(i.isMultiple(of:2) ? spectrum[n]:-spectrum[n]))*0.5
            for j in 1..<n {
                v+=spectrum[j]*cosf(Float.pi*Float(i*j)/Float(n))
            }
            coefficients.append(v/Float(i==n ? 2*n:n))
        }
        // The normalized, positive central lobe gives a local reference
        // without the undershoot of the signed filter beside bright lights.
        let core=coefficients.prefix { $0.x>0 }.count
        let center=1-2*coefficients.reduce(Float(0)) { $0+$1.x }
        let mass=center+2*coefficients.prefix(core).reduce(Float(0)) { $0+$1.x }
        taps=coefficients.enumerated().map { i,w in SIMD3(w,i<core ? w.x/mass:0) }
    }

    func apply(_ master:MTLBuffer, width:Int, height:Int, gpu:GPU) throws {
        let count=width*height
        let main=try gpu.buffer(count*8), correction=try gpu.buffer(count*8)
        try gpu.commands("Film MTF") { cb in
            for axis in [0,1] {
                var shape=SIMD4<Int32>(Int32(width),Int32(height),Int32(taps.count),axis==0 ? 0:Int32(sign))
                try gpu.schedule("filmMTF",count:count,on:cb) { e in
                    e.setBuffer(master,offset:0,index:0)
                    e.setBuffer(main,offset:0,index:1)
                    e.setBuffer(correction,offset:0,index:2)
                    taps.withUnsafeBytes { e.setBytes($0.baseAddress!,length:$0.count,index:3) }
                    e.setBytes(&shape,length:16,index:4)
                }
            }
        }
    }
}

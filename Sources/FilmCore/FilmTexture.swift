import Foundation
import Metal
import simd

/// The measured layer curves are parameterized by log exposure. Reindex
/// them once by developed CMY density so grain follows the DIR correction.
struct FilmLayers {
    private struct Profile: Decodable {
        let use, antihalation: String
        let layers: [[RGB]]
        static let profiles: [String:Profile] = {
            let url=Assets.directory.appendingPathComponent("Emulsions.json")
            guard let data=try? Data(contentsOf:url) else { return [:] }
            return (try? JSONDecoder().decode([String:Profile].self,from:data)) ?? [:]
        }()
    }
    let bounceRadius: Float
    let reflection: RGB
    let maximum: RGB
    let layerMaxima: [RGB]
    let byDensity: MTLBuffer

    init(_ id:String, _ gpu:GPU) throws {
        guard let stock=ColorStock.catalog.first(where:{ $0.id==id }), let profile=Profile.profiles[id],
              profile.layers.count==256, profile.layers.allSatisfy({ $0.count==3 }) else {
            throw DragonError("Could not load the film emulsion layers.")
        }
        bounceRadius = profile.use=="cine" ? 50:65
        switch profile.antihalation {
        case "strong": reflection=[0.015,0.005,0]
        case "weak": reflection=[0.08,0.02,0]
        default: reflection=[0.30,0.10,0.015]
        }
        maximum=stock.curves.reduce(.zero,simd_max)
        layerMaxima=(0..<3).map { layer in profile.layers.reduce(RGB.zero) { simd_max($0,$1[layer]) } }
        let count=1024
        var tables=[RGB](repeating:.zero,count:3*count)
        for c in 0..<3 {
            let order=stock.curves.indices.sorted { stock.curves[$0][c] < stock.curves[$1][c] }
            var hi=1
            for i in 0..<count {
                let level=Float(i)/Float(count-1)*maximum[c]
                while hi<255 && stock.curves[order[hi]][c]<level { hi+=1 }
                let l=order[hi-1], h=order[hi]
                let t=(level-stock.curves[l][c])/max(1e-8,stock.curves[h][c]-stock.curves[l][c])
                // The separately fitted layer curves don't sum exactly to
                // the measured stock curve. Use them as proportions so the
                // expected grain density matches the clean dye in each channel.
                var amounts=RGB.zero
                for layer in 0..<3 {
                    let a=profile.layers[l][layer][c], b=profile.layers[h][layer][c]
                    amounts[layer]=max(0,a+(b-a)*max(0,min(1,t)))
                }
                let total=amounts.sum()
                for layer in 0..<3 {
                    tables[layer*count+i][c]=level*(total>0 ? amounts[layer]/total : 1/3)
                }
            }
        }
        byDensity=try gpu.upload(tables)
    }
}

/// All spatial passes run on the same queue as the RAW decoder. A, B, C and
/// the grain accumulator are reused across channels, layers and bounces.
struct TextureRenderer {
    let gpu: GPU
    let width,height: Int
    private var count: Int { width*height }

    func process(_ raw:MTLBuffer, _ table:FilmTable, _ fx:FilmTexture,
                 _ params:[SIMD4<Float>]) throws -> MTLBuffer {
        let pitch=fx.formatMM*1000/Float(max(width,height))
        let a=try gpu.buffer(count*8), b=try gpu.buffer(count*8), scratch=try gpu.buffer(count*8)
        try gpu.commands("Film exposure and emulsion") { cb in
            if fx.useHalation {
                try gpu.schedule("filmExpose",count:count,on:cb) { e in
                    e.setBuffer(raw,offset:0,index:0)
                    e.setBuffer(fx.mtf ? b:a,offset:0,index:1)
                    e.setBuffer(table.color?.sensor ?? raw,offset:0,index:2)
                    params.withUnsafeBytes { e.setBytes($0.baseAddress!,length:$0.count,index:3) }
                }
                // The measured MTF includes emulsion spread. Keep back
                // reflection, but never cascade two emulsion responses.
                if !fx.mtf { try scatter(cb,a,b,scratch,fx,pitch) }
                try reflect(cb,b,a,scratch,fx,pitch,table.color?.layers)
            }
            try gpu.schedule("filmDensity",count:count,on:cb) { e in
                e.setBuffer(fx.useHalation ? a:raw,offset:0,index:0)
                e.setBuffer(b,offset:0,index:1)
                e.setBuffer(table.color?.curves ?? raw,offset:0,index:2)
                e.setBuffer(table.color?.sensor ?? raw,offset:0,index:3)
                params.withUnsafeBytes { e.setBytes($0.baseAddress!,length:$0.count,index:4) }
            }
            if fx.useGrain {
                if let color=table.color {
                    try grain(cb,b,a,scratch,fx,pitch,color.layers)
                } else {
                    try silverGrain(cb,b,a,scratch,fx,pitch)
                }
            }
        }
        return fx.useGrain ? a:b
    }

    /// Discrete Gaussian, normalized separately for each emulsion channel.
    /// The second pass also combines the original or earlier lobes.
    private func blur(_ cb:MTLCommandBuffer, _ source:MTLBuffer, _ target:MTLBuffer, _ temp:MTLBuffer,
                      sigma:RGB, weight:RGB, original:RGB = .zero, add:Bool=false,
                      reference:MTLBuffer?=nil, unitVariance:Bool=false) throws {
        let n=Int((3*sigma.maxChannel).rounded())
        var taps=[RGB](repeating:.zero,count:n+1)
        for channel in 0..<3 {
            let s=sigma[channel]
            let r=Int((3*s).rounded())
            var total:Float=1
            taps[0][channel]=1
            if r==0 { continue }
            for i in 1...r {
                let q=Float(i)/s
                let k=expf(-0.5*q*q)
                taps[i][channel]=k
                total+=2*k
            }
            for i in 0...r { taps[i][channel]/=total }
        }
        // The RMS gain of a separable 2D blur on white noise equals the
        // sum of squared 1D coefficients. Keep cloud size independent of RMS.
        var gain=weight
        if unitVariance {
            var energy=taps[0]*taps[0]
            for tap in taps.dropFirst() { energy+=2*tap*tap }
            gain/=energy
        }
        let coefficients=try gpu.upload([gain,original]+taps)
        for axis in (n==0 ? 1:0)...1 {
            var shape=SIMD4<UInt32>(UInt32(width),UInt32(height),UInt32(n),UInt32(axis)+(add ? 2:0))
            try gpu.schedule("blurAxis",count:count,on:cb) { e in
                e.setBuffer(axis==0 || n==0 ? source:temp,offset:0,index:0)
                e.setBuffer(axis==0 ? temp:target,offset:0,index:1)
                e.setBuffer(reference ?? source,offset:0,index:2)
                e.setBuffer(coefficients,offset:0,index:3)
                e.setBytes(&shape,length:16,index:4)
            }
        }
    }

    private func scatter(_ cb:MTLCommandBuffer, _ input:MTLBuffer, _ output:MTLBuffer, _ temp:MTLBuffer,
                         _ fx:FilmTexture, _ pitch:Float) throws {
        let weight=RGB(0.78,0.65,0.67)
        let core=RGB(2.2,2,1.6)/pitch
        let tail=RGB(9.3,9.7,9.1)/pitch
        try blur(cb,input,output,temp,sigma:core,weight:(1-weight)*fx.scatter,
                 original:RGB(repeating:1-fx.scatter))
        guard fx.scatter>0 else { return }
        let fit:[(Float,Float)]=[(0.1633,0.5360),(0.6496,1.5236),(0.1870,2.7684)]
        for (amplitude,ratio) in fit {
            try blur(cb,input,output,temp,sigma:tail*ratio,weight:weight*(fx.scatter*amplitude/0.9999),add:true)
        }
    }

    private func reflect(_ cb:MTLCommandBuffer, _ input:MTLBuffer, _ output:MTLBuffer, _ temp:MTLBuffer,
                         _ fx:FilmTexture, _ pitch:Float, _ layers:FilmLayers?) throws {
        let total=(layers?.reflection ?? RGB(repeating:0.045))*fx.halationStrength
        let direct=1/(1+total)
        let radius=(layers?.bounceRadius ?? 65)*fx.halationScale/pitch
        // Three reflections, rho = 0.5. Renormalizing keeps a flat field flat.
        for (i,w) in [Float(4)/7,Float(2)/7,Float(1)/7].enumerated() {
            let sigma=fx.halationStrength>0 ? radius*sqrtf(Float(i+1)):0
            try blur(cb,input,output,temp,sigma:RGB(repeating:sigma),weight:total*direct*w,
                     original:i==0 ? direct:.zero,add:i>0)
            if fx.halationStrength==0 { break }
        }
    }

    private func silverGrain(_ cb:MTLCommandBuffer, _ density:MTLBuffer, _ output:MTLBuffer,
                             _ temp:MTLBuffer, _ fx:FilmTexture, _ pitch:Float) throws {
        try gpu.schedule("silverNoise",count:count,on:cb) { e in
            e.setBuffer(output,offset:0,index:0)
        }
        let size=sqrtf(fx.grainArea/0.2)
        let radii=RGB(hypotf(0.4,6.5*size/pitch),hypotf(0.3,2.4*size/pitch),0)
        try blur(cb,output,output,temp,sigma:radii,weight:.one,unitVariance:true)
        var strength=min(0.18,0.047*fx.grainStrength*sqrtf(size*35/fx.formatMM))
        try gpu.schedule("silverGrain",count:count,on:cb) { e in
            e.setBuffer(output,offset:0,index:0)
            e.setBuffer(density,offset:0,index:1)
            e.setBytes(&strength,length:4,index:2)
        }
    }

    private func grain(_ cb:MTLCommandBuffer, _ dyes:MTLBuffer, _ output:MTLBuffer, _ temp:MTLBuffer,
                       _ fx:FilmTexture, _ pitch:Float, _ layers:FilmLayers) throws {
        let sum=try gpu.buffer(count*8)
        let maxima=layers.layerMaxima.reduce(.zero,+)
        let layerScales:[Float]=[2,1,0.5]
        for (k,layerScale) in layerScales.enumerated() {
            let fraction=layers.layerMaxima[k]/maxima
            let low=fraction*0.03
            let high=layers.layerMaxima[k]+low
            let particleScale: Float = fx.grainArea * layerScale
            let area = RGB(1.6,1.6,3.2) * RGB(repeating:particleScale)
            let particles:RGB=fraction*(pitch*pitch)/area
            let perParticle:RGB=high/particles
            let config:[SIMD4<Float>]=[.init(low,Float(k)),.init(high,0),
                                        .init(particles,0),.init(perParticle/layers.maximum,0)]
            try gpu.schedule("sampleLayer",count:count,on:cb) { e in
                e.setBuffer(dyes,offset:0,index:0)
                e.setBuffer(output,offset:0,index:1)
                e.setBuffer(layers.byDensity,offset:0,index:2)
                config.withUnsafeBytes { e.setBytes($0.baseAddress!,length:$0.count,index:3) }
            }
            try blur(cb,output,sum,temp,sigma:perParticle.applying(sqrtf),weight:.one,add:k>0)
        }
        let spread=0.03/pitch
        if spread>0.05 {
            var variance=log1pf(spread*spread)
            try gpu.schedule("microStructure",count:count,on:cb) { e in
                e.setBuffer(output,offset:0,index:0)
                e.setBytes(&variance,length:4,index:1)
            }
            if 0.2/pitch>0.4 {
                try blur(cb,output,output,temp,sigma:RGB(repeating:0.2/pitch),weight:.one)
            }
            try gpu.schedule("applyClumps",count:count,on:cb) { e in
                e.setBuffer(sum,offset:0,index:0)
                e.setBuffer(output,offset:0,index:1)
            }
        }
        var fog=SIMD4<Float>(0.03/layers.maximum,0)
        try gpu.schedule("grainResidual",count:count,on:cb) { e in
            e.setBuffer(sum,offset:0,index:0)
            e.setBuffer(dyes,offset:0,index:1)
            e.setBytes(&fog,length:16,index:2)
        }
        // 3.2 µm dye spread plus a subpixel sampling floor gives σ ≈ 0.65 px
        // at 6K / 35 mm. Partially compensate for smoothing wider clouds.
        let sigma=hypotf(0.35,3.2/pitch)
        let strength=fx.grainStrength*sqrtf(sigma/0.65)
        try blur(cb,sum,output,temp,sigma:RGB(repeating:sigma),weight:RGB(repeating:strength),
                 original:.one,reference:dyes)
    }
}

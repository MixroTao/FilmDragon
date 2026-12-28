import CoreImage
import Foundation
import Metal
import simd

final class GPU {
    let device: MTLDevice
    let context: CIContext
    private let queue: MTLCommandQueue
    private let functions: [String: MTLComputePipelineState]
    static let space = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)!
    static let p3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let q = device.makeCommandQueue() else {
            throw DragonError("No Metal GPU available. Run on a Mac with Metal support.")
        }
        self.device = device
        queue = q
        context = CIContext(mtlCommandQueue:q, options:[.workingColorSpace: Self.space,
            .workingFormat: CIFormat.RGBAf, .cacheIntermediates:false])
        let options = MTLCompileOptions()
        options.mathMode = .safe
        let library = try device.makeLibrary(source:Shaders.source, options:options)
        var compiled: [String: MTLComputePipelineState] = [:]
        for key in ["lensCorrection","highlightSupport","develop","finishMaster","ratios","extrema","packMap",
                    "filmMTF","filmExpose","filmDensity","blurAxis","sampleLayer","grainResidual","silverNoise","silverGrain","microStructure","applyClumps"] {
            guard let fn = library.makeFunction(name:key) else { throw DragonError("Could not load the Metal shader.") }
            compiled[key] = try device.makeComputePipelineState(function:fn)
        }
        functions = compiled
    }

    func buffer(_ length: Int) throws -> MTLBuffer {
        guard length > 0, length <= device.maxBufferLength,
              let data = device.makeBuffer(length:length,options:.storageModeShared)
        else { throw DragonError("Insufficient memory. Reduce parallel jobs.") }
        return data
    }
    func upload(_ entries: [RGB]) throws -> MTLBuffer {
        let b = try buffer(entries.count * MemoryLayout<RGB>.stride)
        entries.withUnsafeBytes { b.contents().copyMemory(from:$0.baseAddress!,byteCount:$0.count) }
        return b
    }
    func run(_ name: String, count: Int, _ bind: (MTLComputeCommandEncoder) -> Void) throws {
        try commands(name) { cb in try schedule(name, count:count, on:cb, bind) }
    }
    func commands(_ name: String, _ encode: (MTLCommandBuffer) throws -> Void) throws {
        guard let cb = queue.makeCommandBuffer() else { throw DragonError("Cannot start the Metal renderer.") }
        cb.label = name
        try encode(cb)
        cb.commit()
        cb.waitUntilCompleted()
        if let error = cb.error { throw error }
    }
    func schedule(_ name: String, count: Int, on cb:MTLCommandBuffer, _ bind: (MTLComputeCommandEncoder) -> Void) throws {
        guard let pipeline = functions[name], let enc = cb.makeComputeCommandEncoder()
        else { throw DragonError("Cannot start the Metal renderer.") }
        enc.label=name
        enc.setComputePipelineState(pipeline)
        bind(enc)
        let width = min(pipeline.maxTotalThreadsPerThreadgroup,pipeline.threadExecutionWidth * 8)
        enc.dispatchThreads(MTLSize(width:count,height:1,depth:1),
                            threadsPerThreadgroup:MTLSize(width:width,height:1,depth:1))
        enc.endEncoding()
    }
}

struct FilmTable {
    struct Color {
        let model: Emulsion
        let curves, scan, sensor: MTLBuffer
        let neutralGains: MTLBuffer?
        let layers: FilmLayers
    }
    let color: Color?
    let odt: MTLBuffer?
    var negative: Bool { color?.model.negative ?? true }
}

struct CurveKey: Hashable {
    let curve: Tone
    let white, peak, adaptation: Float
    let gray, mono: Bool
    init(_ o: Output) {
        let base = BaseCurve(o)
        curve = base.type
        white = base.white
        peak = curve == .rcm ? o.peak : 0
        adaptation = curve == .rcm ? o.adaptation : 0
        gray = base.gray
        mono = base.mono
    }
}

/// Small bounded caches shared between the preview and export queue.
/// Only construction of a new table is serialized.
final class Tables {
    private let lock = NSLock()
    private var film: (Film,FilmTable)?
    private var gamut: (Gamut,MTLBuffer)?
    private var sdr: (CurveKey,MTLBuffer)?
    func get(_ r: Recipe, _ gpu: GPU) throws -> (FilmTable?,MTLBuffer?,MTLBuffer?) {
        lock.lock()
        defer { lock.unlock() }
        // Spatial controls only affect the per-frame kernels.
        var keyFilm=r.film
        keyFilm.texture=FilmTexture()
        keyFilm.lightboxNits=500
        if r.film.enabled, film?.0 != keyFilm {
            var color:FilmTable.Color?
            if keyFilm.stockID != Stock.silverPush.id {
                let m = try Emulsion(r.film)
                let gains = m.neutralGains.isEmpty ? nil : try gpu.upload(m.neutralGains)
                color = FilmTable.Color(model:m,curves:try gpu.upload(m.curves),scan:try gpu.upload(m.scan.entries),
                                        sensor:try gpu.upload(m.sensor),neutralGains:gains,
                                        layers:try FilmLayers(keyFilm.stockID,gpu))
            }
            let useACES = keyFilm.fullACES && (color?.model.negative ?? true)
            let odt = useACES ? try gpu.upload(Cube(acesPeak:keyFilm.acesPeak).entries):nil
            film = (keyFilm,FilmTable(color:color,odt:odt))
        }
        let table = r.film.enabled ? film?.1 : nil
        let o = r.output
        guard o.pipeline == .lut else { return (table,nil,nil) }
        if gamut?.0 != o.gamut {
            let cube = Cube(side:97) { p in
                ColorMath.p3(p.applying(ColorMath.fromPQ),o.gamut).applying(ColorMath.pq)
            }
            gamut = (o.gamut,try gpu.upload(cube.entries))
        }
        let key = CurveKey(o)
        if sdr?.0 != key {
            let tm = BaseCurve(o)
            let cube = Cube(side:65) { p in tm.encoded(p.applying(ColorMath.fromPQ)) }
            sdr = (key,try gpu.upload(cube.entries))
        }
        return (table,gamut?.1,sdr?.1)
    }
}

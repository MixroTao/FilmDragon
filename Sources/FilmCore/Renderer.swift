import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Metal
import Foundation
import simd
import UniformTypeIdentifiers

public enum CameraRAW {
    static let rafSignature = Data("FUJIFILMCCD-RAW ".utf8)
    public static let rafIdentifier="com.fuji.raw-image"
    public static let importTypes: [UTType] = [.rawImage, UTType(rafIdentifier) ?? UTType(importedAs:rafIdentifier,conformingTo:.rawImage)]

    public static func isRAF(_ url:URL) -> Bool { url.pathExtension.lowercased()=="raf" }

    // Photos may advertise the rendered half of a RAW+JPEG pair first.
    public static func preferredIdentifier(_ identifiers:[String]) -> String? {
        if identifiers.contains(rafIdentifier) { return rafIdentifier }
        return identifiers.first { UTType($0)?.conforms(to:.rawImage) == true }
    }

    public static func accepts(_ url: URL) -> Bool {
        guard url.isFileURL, !url.hasDirectoryPath else { return false }
        return isRAF(url) || UTType(filenameExtension:url.pathExtension.lowercased())?.conforms(to:.rawImage) == true
    }

    // CIRAWFilter can also open rendered images with a misleading RAW extension.
    public static func source(for url: URL) -> CGImageSource? {
        try? validatedSource(for: url)
    }

    private static func validatedSource(for url: URL) throws -> CGImageSource? {
        guard accepts(url) else { return nil }
        if isRAF(url) {
            // Check the container before passing a type hint. A JPEG renamed
            // to .RAF must never enter development as an original.
            guard let file=try? FileHandle(forReadingFrom:url) else { return nil }
            defer { try? file.close() }
            guard let header = try file.read(upToCount: 116), header.starts(with: rafSignature) else { return nil }
            // A truncated copy may still have a complete embedded thumbnail.
            // Check the declared sensor length before asking Image I/O for pixels.
            guard header.count == 116 else { throw incompleteRAF }
            let start = header[100..<104].reduce(0) { ($0 << 8) | Int($1) }
            let length = header[104..<108].reduce(0) { ($0 << 8) | Int($1) }
            if let size = try? file.seekToEnd(), start + length > size { throw incompleteRAF }
        }
        let options = isRAF(url) ? [kCGImageSourceTypeIdentifierHint:rafIdentifier] as CFDictionary : nil
        guard let source=CGImageSourceCreateWithURL(url as CFURL,options),
              let id=CGImageSourceGetType(source) as String?,
              preferredIdentifier([id]) != nil, CGImageSourceGetCount(source)>0 else { return nil }
        return source
    }

    enum Input: String { case file, hinted, expanded }
    enum PixelFailure: Error { case missing, empty, render(Error) }
    private static var incompleteRAF: DragonError {
        DragonError("Incomplete RAF. Copy the original file from the camera again.")
    }

    // Core Image can return a valid filter for an unsupported RAF and only
    // fail at outputImage or lazy evaluation. Keep the pixel read inside the
    // retry boundary. Never retry app processing or allocation failures here.
    static func read<T>(_ url: URL, decoderVersion: String?,
                        using consume: (CIRAWFilter, Input) throws -> T) throws -> T {
        let raf = isRAF(url) && accepts(url)
        let identified = try validatedSource(for: url) != nil
        var lastFailure: PixelFailure?
        func attempt(_ input: Input, _ make: () -> CIRAWFilter?) throws -> T? {
            try autoreleasepool {
                guard let raw = make() else { return nil }
                func readPixels(_ filter: CIRAWFilter) throws -> T? {
                    if raf {
                        let size = filter.nativeSize
                        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else { return nil }
                    }
                    do { return try consume(filter, input) }
                    catch let failure as PixelFailure { lastFailure = failure; return nil }
                }
                if let result = try readPixels(raw) { return result }
                // Honour a supported manual choice in Pro. For Auto, use a
                // fresh filter for each other version advertised for this file.
                if input != .file, !raw.supportedDecoderVersions.contains(where: { $0.rawValue == decoderVersion }) {
                    for version in raw.supportedDecoderVersions.reversed() where version != raw.decoderVersion {
                        guard let other = make() else { continue }
                        other.decoderVersion = version
                        if let result = try readPixels(other) { return result }
                    }
                }
                return nil
            }
        }
        if identified, let output = try attempt(.file, { CIRAWFilter(imageURL: url) }) { return output }
        if raf, let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.starts(with: rafSignature) {
            if identified, let output = try attempt(.hinted, {
                CIRAWFilter(imageData: data, identifierHint: rafIdentifier)
            }) { return output }
            if let unpacked = RAFCompression(data)?.expanded(),
               let output = try attempt(.expanded, {
                   CIRAWFilter(imageData: unpacked, identifierHint: rafIdentifier)
               }) { return output }
            if data.count >= 148 {
                if case .render(let error) = lastFailure { throw error }
                let model = String(decoding: data[28..<60].prefix(while: { (32...126).contains($0) }), as: UTF8.self)
                    .trimmingCharacters(in: .whitespaces)
                let message = DragonError("Cannot develop this RAF. Try a system update or convert the original to lossless DNG.")
                if !model.isEmpty { throw DragonError(model + " · " + message.localizedDescription) }
                throw message
            }
        }
        switch lastFailure {
        case .missing: throw DragonError("No RAW pixels. Check support for this camera and decoder.")
        case .empty: throw DragonError("The RAW decoder returned an empty frame. Check Metal and camera support.")
        case .render(let error): throw error
        case nil: throw DragonError("Cannot decode RAW. Check the camera model, compression and file integrity.")
        }
    }
}

public final class RawFrame {
    public let width, height: Int
    let linear: MTLBuffer
    public let camera: CameraInfo?
    let recoveryWhite:Float?
    init(width: Int, height: Int, linear: MTLBuffer, camera: CameraInfo? = nil, recoveryWhite:Float? = nil) {
        self.recoveryWhite=recoveryWhite
        self.camera=camera
        self.width=width
        self.height=height
        self.linear=linear
    }
}

public final class Frame {
    public let width, height: Int
    public let output: Output
    let hdr, base: MTLBuffer
    init(_ w: Int, _ h: Int, _ o: Output, _ hdr: MTLBuffer, _ sdr: MTLBuffer) {
        width=w
        height=h
        output=o
        self.hdr=hdr
        base=sdr
    }
    public func hdrValue(x: Int, y: Int) -> SIMD3<Float> {
        RGB(hdr.contents().assumingMemoryBound(to: HalfPixel.self)[y*width+x])
    }
    public func baseValue(x: Int, y: Int) -> SIMD3<Float> {
        RGB(base.contents().assumingMemoryBound(to: BytePixel.self)[y*width+x])/255
    }
    public func statistics() -> (histogram: [Int], peak: Float, extended: Float) {
        var bins=[Int](repeating:0,count:144)
        var peak: Float=0
        var bright=0
        let step=max(1, width*height/160000)
        let p=hdr.contents().assumingMemoryBound(to:HalfPixel.self)
        var total=0
        for i in stride(from:0,to:width*height,by:step) {
            let pixel = RGB(p[i])
            let level = pixel.maxChannel
            if !level.isFinite { continue }
            peak=max(peak,level)
            if level > 1 { bright += 1 }
            let luma=dot(pixel,[0.22897456,0.69173852,0.07928691])
            let k = Int((log2f(max(luma,0.0009765625))+10)*9)
            bins[min(143,max(0,k))] += 1
            total += 1
        }
        return (bins, peak, Float(bright)/Float(max(1,total)))
    }
}

public final class Renderer {
    let gpu: GPU
    private let tables = Tables()
    private let meter = PreviewMeter()
    public var deviceName: String { gpu.device.name }
    public init() throws { gpu = try GPU() }

    public static func inspect(_ url: URL, decoderVersion: String? = nil) throws -> CameraInfo {
        try CameraRAW.read(url, decoderVersion: decoderVersion) { raw, _ in
            metadata(raw,url,decoderVersion)
        }
    }

    private static func metadata(_ raw: CIRAWFilter, _ url: URL, _ requested:String?) -> CameraInfo {
        let tiff = raw.properties[kCGImagePropertyTIFFDictionary as String] as? [String:Any]
        let model=(tiff?[kCGImagePropertyTIFFModel as String] as? String ?? "")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        let versions=raw.supportedDecoderVersions
        let decoders=RAWDecoderInfo(make:tiff?[kCGImagePropertyTIFFMake as String] as? String ?? "",
                                    model:model,system:raw.decoderVersion.rawValue,
                                    supported:versions.map(\.rawValue),requested:requested)
        // Camera tuning, as-shot white balance and available corrections can
        // change with the decoder. Select it before reading any of them.
        if raw.decoderVersion.rawValue != decoders.active,
           let version=versions.first(where: { $0.rawValue==decoders.active }) {
            raw.decoderVersion=version
        }
        let swap = raw.orientation.rawValue >= 5
        let size = raw.nativeSize
        var supported = false
        if #available(macOS 26.0, iOS 26.0, *) { supported=raw.isHighlightRecoverySupported }
        var info=CameraInfo(width:Int(swap ? size.height:size.width),height:Int(swap ? size.width:size.height),
                          temperature:raw.neutralTemperature,tint:raw.neutralTint,baseline:raw.baselineExposure,
                          camera:model.isEmpty ? url.pathExtension.uppercased():model,
                          recoverySupported:supported,decoders:decoders)
        info.lensSupport = .native(supported:raw.isLensCorrectionSupported,enabled:raw.isLensCorrectionEnabled)
        if info.lensSupport == .unavailable,
           let profile=LensProfile.match(properties:raw.properties,size:size,extension:url.pathExtension,url:url) {
            info.lensProfile=profile
            info.lensSupport=profile.support
        }
        return info
    }

    public func decode(_ url: URL, develop d: Develop, maxEdge: Int? = nil) throws -> RawFrame {
        try CameraRAW.read(url, decoderVersion: d.decoderVersion) { raw, input in
            try decode(raw, input: input, url: url, develop: d, maxEdge: maxEdge)
        }
    }

    func decode(_ raw: CIRAWFilter, input: CameraRAW.Input, url: URL,
                develop d: Develop, maxEdge: Int?) throws -> RawFrame {
        var camera=Self.metadata(raw,url,d.decoderVersion)
        raw.exposure=0
        raw.boostAmount=0
        raw.boostShadowAmount=0
        raw.shadowBias=0
        raw.isGamutMappingEnabled=false
        raw.extendedDynamicRangeAmount=0
        if raw.isLocalToneMapSupported { raw.localToneMapAmount=0 }
        if raw.isContrastSupported { raw.contrastAmount=0 }
        // Meter the original as-shot rendering, independent of edits and output size.
        let reading=meter.estimate(url,input:input,raw:raw,context:gpu.context,lens:camera.lensProfile)
        camera.previewEV=reading.ev
        if let reduction=reading.lightReduction, var profile=camera.lensProfile {
            profile.lightReduction=reduction
            camera.lensProfile=profile
            camera.lensSupport=profile.support
        }
        if let maxEdge {
            let size = raw.nativeSize
            raw.scaleFactor = min(1,Float(maxEdge)/Float(max(size.width,size.height)))
        }
        // Keep preview metering independent of user lens toggles.
        if camera.lensSupport == .apple { raw.isLensCorrectionEnabled=d.lensCorrection }
        if !d.useBaseline { raw.baselineExposure=0 }
        if #available(macOS 26.0, iOS 26.0, *), raw.isHighlightRecoverySupported {
            raw.isHighlightRecoveryEnabled=d.recoverHighlights
        }
        if let t=d.temperature { raw.neutralTemperature=t }
        if let t=d.tint { raw.neutralTint=t }
        guard let image = raw.outputImage, !image.extent.isEmpty else { throw CameraRAW.PixelFailure.missing }
        let rect = image.extent.integral
        guard rect.width<=65535, rect.height<=65535 else { throw DragonError("Unsupported image size.") }
        let w=Int(rect.width), h=Int(rect.height)
        let result = try gpu.buffer(w*h*8)
        let target = CIRenderDestination(bitmapData:result.contents(),width:w,height:h,bytesPerRow:w*8,format:.RGBAh)
        target.colorSpace=GPU.space
        target.isFlipped=true
        target.isClamped=false
        target.alphaMode = .premultiplied
        do {
            let task = try gpu.context.startTask(toRender:image,from:rect,to:target,at:.zero)
            _ = try task.waitUntilCompleted()
        } catch { throw CameraRAW.PixelFailure.render(error) }
        let center=result.contents().assumingMemoryBound(to:HalfPixel.self)[(h/2)*w+w/2]
        guard center.w > 0, HalfBits.read(center.x).isFinite else { throw CameraRAW.PixelFailure.empty }
        // Baseline is already present in the linear pixels. Only remove it
        // for the clipping estimate, never for the actual image.
        let white:Float? = camera.recoverySupported && d.recoverHighlights ? exp2f(raw.baselineExposure):nil
        let linear=try correctLens(result,width:w,height:h,profile:camera.lensProfile,develop:d)
        return RawFrame(width:w,height:h,linear:linear,camera:camera,recoveryWhite:white)
    }

    func correctLens(_ input:MTLBuffer,width:Int,height:Int,profile:LensProfile?,develop:Develop) throws -> MTLBuffer {
        guard let p=profile?.parameters(width:width,height:height,develop:develop) else { return input }
        let result=try gpu.buffer(width*height*8)
        try gpu.run("lensCorrection",count:width*height) { enc in
            enc.setBuffer(input,offset:0,index:0)
            enc.setBuffer(result,offset:0,index:1)
            p.withUnsafeBytes { enc.setBytes($0.baseAddress!,length:$0.count,index:2) }
        }
        return result
    }

    public func develop(_ input: RawFrame, recipe: Recipe) throws -> Frame {
        try develop(input,recipe:recipe,targetSize:recipe.output.dimensions(width:input.width,height:input.height))
    }

    /// A reduced RAW decode may round one axis by a pixel. Use the intended
    /// aspect ratio of the native sensor when finishing a mobile-sized export.
    func develop(_ input: RawFrame, recipe: Recipe, targetSize: (width:Int,height:Int)) throws -> Frame {
        var r=recipe
        r.output=recipe.output.resolved
        let o=r.output, w=input.width, h=input.height
        try o.validate()
        let size=targetSize
        guard size.width>0, size.height>0, size.width<=w, size.height<=h else {
            throw DragonError("Cannot resize the HDR image.")
        }
        let resizing=size != (w,h)
        let (film, gamut, sdr) = try tables.get(r,gpu)
        let fx=r.film.texture
        let mtf=film != nil && fx.enabled && fx.mtf
        let spatial=film != nil && (fx.useHalation || fx.useGrain)
        if mtf || spatial { try fx.validate() }
        let c=BaseCurve(o)
        let colorFilm=film?.color
        let m=colorFilm?.model
        let camera=(m?.camera ?? matrix_identity_float3x3).transpose
        let inhibition=m?.inhibitor ?? matrix_identity_float3x3
        let algorithm: Float = c.type == .reinhard ? 0 : (c.type == .clip ? 1 : 2)
        let matchEV = r.develop.matchPreview ? (input.camera?.previewEV ?? 0) : 0
        var highlightParams=SIMD4<Float>.zero
        var highlights=input.linear
        if film==nil, r.develop.recoverHighlights, let white=input.recoveryWhite, white.isFinite, white>0 {
            // One extra row and column keep bilinear sampling valid at both borders.
            let step=2*max(1,(max(w,h)+256)/512)
            let columns=(w-1)/step+2, rows=(h-1)/step+2
            var dims=SIMD4<UInt32>(UInt32(w),UInt32(h),UInt32(columns),UInt32(step))
            var scale=1/white
            highlights=try gpu.buffer(columns*rows*MemoryLayout<Float>.stride)
            try gpu.run("highlightSupport",count:columns*rows) { enc in
                enc.setBuffer(input.linear,offset:0,index:0)
                enc.setBuffer(highlights,offset:0,index:1)
                enc.setBytes(&dims,length:16,index:2)
                enc.setBytes(&scale,length:4,index:3)
            }
            highlightParams = .init(Float(w),Float(columns),Float(step),scale)
        }
        let tones=RGB(r.develop.shadowEV,r.develop.midGrayEV,r.develop.highlightEV)
        let params: [SIMD4<Float>] = [
            .init(exp2f(r.develop.ev + matchEV), film == nil ? 0:1, m?.minimum ?? 0, m?.indexScale ?? 1),
            .init(camera[0],0),.init(camera[1],0),.init(camera[2],0),
            .init(c.white,c.c2,c.c3,algorithm),
            .init(o.pipeline == .lut ? 1:0, o.gamut == .compress ? 1:0, c.gray ? 1:0, c.mono ? 1:0),
            .init(ColorMath.slope,(resizing || mtf) ? 1:0),
            .init(inhibition[0],0),.init(inhibition[1],0),.init(inhibition[2],0),
            .init(film?.negative == true ? 1:0, r.film.strictADX ? 1:0, film?.odt != nil ? 1:0, r.film.lightboxNits/referenceWhite),
            .init(Emulsion.firstExposure,Emulsion.samplesPerDecade,Float(m?.neutralGains.count ?? 0),
                  r.develop.useOOTF ? ColorMath.sceneWhite:0),
            .init(spatial ? 1:0,fx.useHalation ? 1:0,film != nil && colorFilm == nil ? 1:0,0),
            highlightParams,
            .init(tones,tones == .zero ? 0:1)
        ]
        let source: MTLBuffer
        if spatial, let film {
            source=try TextureRenderer(gpu:gpu,width:w,height:h).process(input.linear,film,fx,params)
        } else { source=input.linear }
        let full=try gpu.buffer(w*h*8), base=try gpu.buffer(size.width*size.height*4)
        try gpu.run("develop",count:w*h) { enc in
            let buffers = [input.linear,full,base,colorFilm?.curves ?? input.linear,
                           colorFilm?.scan ?? input.linear,gamut ?? input.linear,sdr ?? input.linear]
            for (i,b) in buffers.enumerated() { enc.setBuffer(b,offset:0,index:i) }
            enc.setBuffer(colorFilm?.sensor ?? input.linear,offset:0,index:8)
            enc.setBuffer(film?.odt ?? input.linear,offset:0,index:9)
            enc.setBuffer(source,offset:0,index:10)
            enc.setBuffer(colorFilm?.neutralGains ?? input.linear,offset:0,index:11)
            enc.setBuffer(highlights,offset:0,index:12)
            params.withUnsafeBytes { enc.setBytes($0.baseAddress!,length:$0.count,index:7) }
        }
        guard resizing || mtf else { return Frame(w,h,o,full,base) }
        if mtf {
            let filter=try FilmMTF(stockID:r.film.stockID,longEdge:max(w,h),formatMM:fx.formatMM)
            try filter.apply(full,width:w,height:h,gpu:gpu)
        }
        let master = resizing ? try downsample(full,from:(w,h),to:size) : full
        var curve=params[4], flags=params[5]
        try gpu.run("finishMaster",count:size.width*size.height) { enc in
            enc.setBuffer(master,offset:0,index:0)
            enc.setBuffer(base,offset:0,index:1)
            enc.setBuffer(sdr ?? input.linear,offset:0,index:2)
            enc.setBytes(&curve,length:16,index:3)
            enc.setBytes(&flags,length:16,index:4)
        }
        return Frame(size.width,size.height,o,master,base)
    }

    /// Scale once, after film rendering, in extended linear light. SDR and
    /// the gain map are both derived from this same final pixel grid.
    private func downsample(_ buffer: MTLBuffer, from source: (Int,Int), to size: (Int,Int)) throws -> MTLBuffer {
        let (w,h)=source, (width,height)=size
        let pixels=Data(bytesNoCopy:buffer.contents(),count:w*h*8,deallocator:.custom { [buffer] _,_ in
            withExtendedLifetime(buffer) {}
        })
        let image=CIImage(bitmapData:pixels,bytesPerRow:w*8,size:CGSize(width:w,height:h),
                          format:.RGBAh,colorSpace:GPU.p3)
        let lanczos=CIFilter.lanczosScaleTransform()
        lanczos.inputImage=image.clampedToExtent()
        lanczos.scale=Float(height)/Float(h)
        lanczos.aspectRatio=(Float(width)/Float(w))/lanczos.scale
        guard let reduced=lanczos.outputImage else { throw DragonError("Cannot resize the HDR image.") }
        let result=try gpu.buffer(width*height*8)
        let dest=CIRenderDestination(bitmapData:result.contents(),width:width,height:height,
                                     bytesPerRow:width*8,format:.RGBAh)
        dest.colorSpace=GPU.p3
        dest.isClamped=false
        dest.isFlipped=true
        dest.alphaMode = .premultiplied
        let rect=CGRect(x:0,y:0,width:width,height:height)
        let task=try gpu.context.startTask(toRender:reduced,from:rect,to:dest,at:.zero)
        _=try task.waitUntilCompleted()
        return result
    }

    public func render(_ url: URL, recipe r: Recipe, maxEdge: Int? = nil) throws -> Frame {
        try develop(decode(url,develop:r.develop,maxEdge:maxEdge),recipe:r)
    }

    /// Constructs a linear test target without passing through a camera profile.
    public func target(width: Int, height: Int, recoveryWhite:Float? = nil, sample: (Int, Int) -> SIMD3<Float>) throws -> RawFrame {
        let pixels = try gpu.buffer(width*height*8)
        let p = pixels.contents().assumingMemoryBound(to:HalfPixel.self)
        for y in 0..<height {
            for x in 0..<width { p[y*width+x] = sample(x,y).half }
        }
        return RawFrame(width:width,height:height,linear:pixels,recoveryWhite:recoveryWhite)
    }
}

/// Cache only the global EV and, for eligible CR3 files, the independently
/// estimated peripheral adjustment. Never retain or composite preview pixels.
private final class PreviewMeter {
    final class Reading {
        let ev:Float?
        let lightReduction:Float?
        init(ev:Float?=nil, lightReduction:Float?=nil) {
            self.ev=ev
            self.lightReduction=lightReduction
        }
    }
    private let cache=NSCache<NSString,Reading>()
    init() { cache.countLimit=256 }

    func estimate(_ url:URL, input:CameraRAW.Input, raw:CIRAWFilter, context:CIContext, lens:LensProfile?) -> Reading {
        let stamp=try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
        let key="\(input.rawValue):\(raw.decoderVersion.rawValue):\(stamp?.timeIntervalSinceReferenceDate ?? 0):\(url.path)" as NSString
        if let value=cache.object(forKey:key) { return value }
        let reading=measure(url,raw:raw,context:context,lens:lens) ?? Reading()
        cache.setObject(reading,forKey:key)
        return reading
    }

    private func measure(_ url:URL, raw:CIRAWFilter, context:CIContext, lens:LensProfile?) -> Reading? {
        // Never synthesize a reference from the RAW when the camera supplied none.
        let options:[CFString:Any]=[kCGImageSourceThumbnailMaxPixelSize:512,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceCreateThumbnailFromImageIfAbsent:false]
        guard let source=CameraRAW.source(for:url),
              let thumb=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              min(thumb.width,thumb.height)>=96 else { return nil }
        let original=raw.scaleFactor
        defer { raw.scaleFactor=original }
        raw.scaleFactor=min(1,512/Float(max(raw.nativeSize.width,raw.nativeSize.height)))
        guard let scene=raw.outputImage else { return nil }
        let preview=CIImage(cgImage:thumb,options:[.toneMapHDRtoSDR:false])
        let aspect=scene.extent.width/scene.extent.height
        guard aspect.isFinite, abs(aspect*CGFloat(thumb.height)/CGFloat(thumb.width)-1)<0.025 else { return nil }
        func samples(_ image:CIImage, _ width:Int, _ height:Int) -> [SIMD4<Float>] {
            let r=image.extent
            let local=image.transformed(by:.init(translationX:-r.minX,y:-r.minY))
            let reduced=local.transformed(by:.init(scaleX:CGFloat(width)/r.width,y:CGFloat(height)/r.height),
                                          highQualityDownsample:true)
            var pixels=[SIMD4<Float>](repeating:.zero,count:width*height)
            context.render(reduced,toBitmap:&pixels,rowBytes:width*16,
                           bounds:CGRect(x:0,y:0,width:width,height:height),format:.RGBAf,colorSpace:GPU.space)
            return pixels
        }
        // The radial comparison needs the geometry of the as-shot preview,
        // independent of both the user's switches and the global EV meter.
        var reduction:Float?
        if let field=lens?.peripheralLight, let warp=lens?.embeddedWarp,
           (96...640).contains(scene.extent.width), (96...640).contains(scene.extent.height) {
            let w=Int(scene.extent.width.rounded()), h=Int(scene.extent.height.rounded())
            reduction=field.estimate(scene:samples(scene,w,h),preview:samples(preview,w,h),
                                     width:w,height:h,warp:warp)
        }
        let width=128, height=96
        let luma=SIMD4<Float>(0.26270021,0.67799807,0.05930172,0)
        var stops=[Float]()
        for (a,b) in zip(samples(scene,width,height),samples(preview,width,height)) {
            let linear=dot(a,luma), display=dot(b,luma)
            // Reject deep noise, clipped JPEG channels and strongly colored lights.
            guard linear>0.002, linear.isFinite, display>0.025, display<0.65,
                  max(b.x,b.y,b.z)<0.94, min(b.x,b.y,b.z)>display*0.2 else { continue }
            // Invert the non-linear branch of the reference OOTF for metering only.
            let code=powf(display*referenceWhite/100,1/2.4)
            let target=powf((code+0.099)/1.099,1/0.45)/(59.5208*ColorMath.sceneWhite)
            stops.append(log2f(target/linear))
        }
        guard stops.count>=width*height/100 else { return Reading(lightReduction:reduction) }
        stops.sort()
        let n=stops.count
        guard stops[n*3/4]-stops[n/4]<1 else { return Reading(lightReduction:reduction) }
        return Reading(ev:min(2,max(-2,stops[n/2])),lightReduction:reduction)
    }
}

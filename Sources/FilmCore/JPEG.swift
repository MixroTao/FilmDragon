import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

private enum Raster {
    // The reference project's OETF is pure 1/2.2. Describe it explicitly with
    // ColorSync, instead of assigning the piecewise Display P3 transfer function.
    static let gammaP3: CGColorSpace = {
        let point: [CGFloat] = [0.950455927,1,1.08905775]
        let gamma: [CGFloat] = [2.2,2.2,2.2]
        let primaries: [CGFloat] = [
            0.486570949,0.228974564,0,
            0.265667693,0.691738522,0.045113382,
            0.198217285,0.079286914,1.043944369
        ]
        return CGColorSpace(calibratedRGBWhitePoint:point,blackPoint:nil,gamma:gamma,matrix:primaries)!
    }()

    static func image(_ data: MTLBuffer, width: Int, height: Int, floating: Bool=false, mono: Bool=false) throws -> CGImage {
        let keep = Unmanaged.passRetained(data as AnyObject)
        guard let provider = CGDataProvider(dataInfo:keep.toOpaque(),data:data.contents(),size:data.length,
                                           releaseData:{ info,_,_ in
            if let info { Unmanaged<AnyObject>.fromOpaque(info).release() }
        }) else { keep.release(); throw DragonError("Cannot access the image buffer.") }
        let bytes = floating ? 8 : (mono ? 1:4)
        let space = floating ? GPU.p3 : (mono ? CGColorSpaceCreateDeviceGray():gammaP3)
        var bits = CGBitmapInfo(rawValue: mono ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)
        if floating { bits.formUnion([.floatComponents,.byteOrder16Little]) }
        guard let result = CGImage(width:width,height:height,bitsPerComponent:floating ? 16:8,
                                   bitsPerPixel:bytes*8,bytesPerRow:width*bytes,space:space,bitmapInfo:bits,
                                   provider:provider,decode:nil,shouldInterpolate:true,intent:.relativeColorimetric)
        else { throw DragonError("Could not create the image.") }
        return result
    }
    static func jpeg(_ image: CGImage, quality: Int) throws -> Data {
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil)
        else { throw DragonError("Cannot start the JPEG encoder.") }
        let properties: [CFString:Any] = [kCGImageDestinationLossyCompressionQuality:Double(quality)/100,
                                          kCGImageDestinationEmbedThumbnail:false]
        CGImageDestinationAddImage(writer,image,properties as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw DragonError("JPEG encoding failed.") }
        return data as Data
    }
    static func readBase(_ jpeg: Data, gpu: GPU, frame: Frame) throws -> MTLBuffer {
        let w=frame.width, h=frame.height
        let buffer=try gpu.buffer(w*h*4)
        guard let src=CGImageSourceCreateWithData(jpeg as CFData,nil),
              let image=CGImageSourceCreateImageAtIndex(src,0,nil),
              let ctx=CGContext(data:buffer.contents(),width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                space:gammaP3,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw DragonError("Failed to decode the SDR base.") }
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        ctx.flush()
        return buffer
    }
}

extension Frame {
    public func preview(hdr show: Bool) throws -> CGImage {
        if show {
            let image = try Raster.image(hdr,width:width,height:height,floating:true)
            return CGImageCreateCopyWithContentHeadroom(max(1,output.peak/referenceWhite),image) ?? image
        }
        return try Raster.image(base,width:width,height:height)
    }
}

public struct Encoded {
    public let data: Data
    public let delivery: Delivery
    public let mapWidth, mapHeight: Int
    /// The gain map's full expansion point. Image I/O may cap the
    /// headroom of the display CGImage below this value.
    public let fileHeadroom: Float
    public let minimumGain, maximumGain: Float?
    public let timings: [Double]

    /// Keep Image I/O's adaptive gain curve attached to the HDR CGImage.
    /// A float bitmap with the same content headroom alone loses that curve.
    public func displayImages() throws -> (hdr:CGImage,sdr:CGImage) {
        let hdrOptions:[CFString:Any]=[
            kCGImageSourceDecodeRequest:kCGImageSourceDecodeToHDR,
            kCGImageSourceShouldAllowFloat:true,
            kCGImageSourceGenerateImageSpecificLumaScaling:true,
            kCGImageSourceShouldCacheImmediately:true
        ]
        let sdrOptions:[CFString:Any]=[kCGImageSourceDecodeRequest:kCGImageSourceDecodeToSDR,
                                        kCGImageSourceShouldCacheImmediately:true]
        guard let src=CGImageSourceCreateWithData(data as CFData,nil),
              let hdr=CGImageSourceCreateImageAtIndex(src,0,hdrOptions as CFDictionary),
              let sdr=CGImageSourceCreateImageAtIndex(src,0,sdrOptions as CFDictionary) else {
            throw DragonError("Cannot read this image.")
        }
        return (hdr,sdr)
    }

    public func write(to url: URL, overwrite: Bool) throws {
        if delivery == .appleHEIC {
            guard url.pathExtension.lowercased()=="heic" else { throw DragonError("Save as .heic.") }
        } else if !["jpg","jpeg"].contains(url.pathExtension.lowercased()) {
            throw DragonError("Save as .jpg or .jpeg.")
        }
        if overwrite { try data.write(to:url,options:.atomic) }
        else { try data.write(to:url,options:.withoutOverwriting) }
    }
}

/// The auxiliary payload and the actual decoded pixels are independent checks.
public struct HDRInspection {
    public let width, height: Int
    public let mapWidth, mapHeight: Int
    public let mono: Bool
    public let iso, legacy: Bool
    public let headroom, peak: Float
}

extension Renderer {
    public func inspectHDR(_ url:URL) throws -> HDRInspection {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let image=CIImage(contentsOf:url,options:[.expandToHDR:true,.toneMapHDRtoSDR:false]),
              !image.extent.isEmpty else { throw DragonError("Cannot read this image.") }
        let iso=CGImageSourceCopyAuxiliaryDataInfoAtIndex(source,0,kCGImageAuxiliaryDataTypeISOGainMap)
        let aux=iso ?? CGImageSourceCopyAuxiliaryDataInfoAtIndex(source,0,kCGImageAuxiliaryDataTypeHDRGainMap)
        let fields=(aux as? [String:Any])?[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String:Any]
        let pixelFormat=fields?["PixelFormat"] as? UInt32
        let mono=pixelFormat==kCVPixelFormatType_OneComponent8 || pixelFormat==kCVPixelFormatType_OneComponent16Half
        // Luminance, not the largest RGB component. JPEG chroma excursions
        // can put one channel above 1 even in an ordinary SDR image.
        let y=CIVector(x:0.2627,y:0.6780,z:0.0593,w:0)
        let luma=image.applyingFilter("CIColorMatrix",parameters:["inputRVector":y,"inputGVector":y,"inputBVector":y])
        let maximum=luma.applyingFilter("CIAreaMaximum",parameters:[kCIInputExtentKey:CIVector(cgRect:image.extent)])
        var pixel=SIMD4<Float>(repeating:.nan)
        gpu.context.render(maximum,toBitmap:&pixel,rowBytes:16,bounds:maximum.extent,format:.RGBAf,colorSpace:GPU.space)
        let peak=max(pixel.x,pixel.y,pixel.z)
        guard peak.isFinite, pixel.w>0 else { throw DragonError("Cannot read this image.") }
        return HDRInspection(width:Int(image.extent.width),height:Int(image.extent.height),
                             mapWidth:fields?["Width"] as? Int ?? 0,mapHeight:fields?["Height"] as? Int ?? 0,
                             mono:mono,iso:iso != nil,legacy:iso==nil && aux != nil,
                             headroom:image.contentHeadroom,peak:peak)
    }

    /// Give the OS both renditions. No automatic HDR-to-SDR tone mapping.
    private func adaptiveHDR(_ frame: Frame) throws -> Encoded {
        let start=ProcessInfo.processInfo.systemUptime
        let o=frame.output
        let base=CIImage(cgImage:try frame.preview(hdr:false),options:[.toneMapHDRtoSDR:false])
        let hdr=CIImage(cgImage:try frame.preview(hdr:true),options:[.toneMapHDRtoSDR:false,
                        .contentHeadroom:max(1.00001,o.peak/referenceWhite)])
        let compression=CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        let options:[CIImageRepresentationOption:Any]=[.hdrImage:hdr,.hdrGainMapAsRGB:false,
                                                        compression:Double(o.quality)/100]
        let p3=CGColorSpace(name:CGColorSpace.displayP3)!
        let data = o.delivery == .appleHEIC
            ? gpu.context.heifRepresentation(of:base,format:.RGBA8,colorSpace:p3,options:options)
            : gpu.context.jpegRepresentation(of:base,colorSpace:p3,options:options)
        // Reject a silent SDR fallback (e.g. unavailable HEIF codec).
        guard let data, let map=CIImage(data:data,options:[.auxiliaryHDRGainMap:true]),
              let decoded=CIImage(data:data,options:[.expandToHDR:true,.toneMapHDRtoSDR:false]),
              decoded.extent.size==hdr.extent.size else {
            throw DragonError("Apple HDR encoding failed or the gain map is missing. Try Ultra HDR JPEG.")
        }
        var headroom=decoded.contentHeadroom
        #if targetEnvironment(simulator)
        // Some simulator runtimes always decode to SDR. Require a real ISO
        // payload here; the host verification step checks its encoded range.
        if headroom == 1, let source=CGImageSourceCreateWithData(data as CFData,nil),
           CGImageSourceCopyAuxiliaryDataInfoAtIndex(source,0,kCGImageAuxiliaryDataTypeISOGainMap) != nil {
            headroom=o.peak/referenceWhite
        }
        #endif
        guard headroom>1, abs(headroom-o.peak/referenceWhite)<0.004 else {
            throw DragonError("Apple HDR encoding failed or the gain map is missing. Try Ultra HDR JPEG.")
        }
        return Encoded(data:data,delivery:o.delivery,mapWidth:Int(map.extent.width),mapHeight:Int(map.extent.height),
                       fileHeadroom:headroom,minimumGain:nil,maximumGain:nil,
                       timings:[ProcessInfo.processInfo.systemUptime-start])
    }

    public func encode(_ f: Frame) throws -> Encoded {
        let start = ProcessInfo.processInfo.systemUptime
        let o=f.output
        try o.validate()
        if o.delivery != .ultraJPEG { return try adaptiveHDR(f) }
        let base=try Raster.jpeg(f.preview(hdr:false),quality:o.quality)
        let sdr = o.pass == .three ? try Raster.readBase(base,gpu:gpu,frame:f) : f.base
        let t1 = ProcessInfo.processInfo.systemUptime
        let w=max(1,f.width/o.mapScale), h=max(1,f.height/o.mapScale)
        let n=w*h
        let logs=try gpu.buffer(n*8)
        var dims=SIMD4<UInt32>(UInt32(f.width),UInt32(f.height),UInt32(w),UInt32(h))
        var mono: UInt32=o.mono ? 1:0
        try gpu.run("ratios",count:n) { e in
            e.setBuffer(f.hdr,offset:0,index:0)
            e.setBuffer(sdr,offset:0,index:1)
            e.setBuffer(logs,offset:0,index:2)
            e.setBytes(&dims,length:16,index:3)
            e.setBytes(&mono,length:4,index:4)
        }
        var count=UInt32(n)
        let chunks=(n+255)/256
        let stats=try gpu.buffer(chunks*8)
        try gpu.run("extrema",count:chunks) { e in
            e.setBuffer(logs,offset:0,index:0)
            e.setBuffer(stats,offset:0,index:1)
            e.setBytes(&count,length:4,index:2)
        }
        let bounds=stats.contents().assumingMemoryBound(to:SIMD2<Float>.self)
        var low: Float=16, high: Float = -16
        for i in 0..<chunks { low=min(low,bounds[i].x); high=max(high,bounds[i].y) }
        guard low.isFinite, high.isFinite, low<=high else { throw DragonError("Invalid gain range.") }
        if high-low < 0.0001 { high=low+0.1 }
        var param=SIMD4<Float>(low,high,o.gamma,Float(mono))
        let pixels=try gpu.buffer(n*(o.mono ? 1:4))
        try gpu.run("packMap",count:n) { e in
            e.setBuffer(logs,offset:0,index:0)
            e.setBuffer(pixels,offset:0,index:1)
            e.setBytes(&param,length:16,index:2)
        }
        let t2 = ProcessInfo.processInfo.systemUptime
        let map = try Raster.jpeg(Raster.image(pixels,width:w,height:h,mono:o.mono),quality:o.quality)
        // Identical channel parameters collapse to one set just as in the XMP-enabled reference.
        let gain = GainInfo(low:low,high:high,gamma:o.gamma,
                            headroom:max(0.00001,log2f(o.peak/referenceWhite)),threeChannels:o.rgbMetadata)
        let data = try Container.mux(primary:base,secondary:map,gain:gain)
        return Encoded(data:data,delivery:o.delivery,mapWidth:w,mapHeight:h,fileHeadroom:exp2f(gain.headroom),
                       minimumGain:low,maximumGain:high,
                       timings:[t1-start,t2-t1,ProcessInfo.processInfo.systemUptime-t2])
    }
}

import Foundation
import simd
import Accelerate

public struct DragonError: LocalizedError {
    public let errorDescription: String?
    public init(_ message: String) { errorDescription = Bundle.main.localizedString(forKey:message,value:message,table:"Localizable") }
}

public struct Develop: Equatable, Sendable {
    public var ev: Float = 0
    public var highlightEV: Float = 0
    public var midGrayEV: Float = 0
    public var shadowEV: Float = 0
    public static let toneRange:ClosedRange<Float> = -2...2
    /// Scene to display rendering for the non-film path only.
    public var useOOTF = true
    public var temperature: Float?
    public var tint: Float?
    /// nil selects the per-camera default. Overrides travel with a grade.
    public var decoderVersion: String?
    public var recoverHighlights = true
    public var lensCorrection = true
    public var correctDistortion = true
    public var correctVignetting = true
    public var useBaseline = true
    public var matchPreview = true
    public init() {}

    /// Mac and iPhone cache the linear RAW before tone, film and display adjustments.
    public var decodeSettings: Develop {
        var raw=self
        raw.ev=0
        raw.highlightEV=0
        raw.midGrayEV=0
        raw.shadowEV=0
        raw.useOOTF=false
        raw.matchPreview=false
        return raw
    }
}

/// Approximate camera aperture widths, not the width of the perforated film.
public enum FilmFormat: Float, CaseIterable, Sendable {
    case super8 = 5.79, super16 = 12.42, super35 = 24.90, vistaVision = 37.72, imax = 70.41
    public static let standard=FilmFormat.vistaVision
}

/// Distances on film are in micrometres. The format is the long edge in mm.
public struct FilmTexture: Hashable, Sendable {
    public var enabled = true
    public var mtf = true
    public var halation = true
    public var halationStrength: Float = 1
    public var halationScale: Float = 1
    public var scatter: Float = 1
    public var grain = true
    public var grainStrength: Float = 1
    public var grainArea: Float = 0.2
    public var formatMM = FilmFormat.standard.rawValue
    public static let formatRange = FilmFormat.super8.rawValue...Float(120)
    public init() {}

    var useHalation: Bool { enabled && halation && (halationStrength > 0 || (!mtf && scatter > 0)) }
    var useGrain: Bool { enabled && grain && grainStrength > 0 }
    func validate() throws {
        guard (0...10).contains(halationStrength), (0.1...4).contains(halationScale),
              (0...1).contains(scatter), (0...3).contains(grainStrength),
              (0.01...2).contains(grainArea), Self.formatRange.contains(formatMM)
        else { throw DragonError("Check film format, halation and grain settings.") }
    }
}

public struct Film: Hashable, Sendable {
    public var enabled = false
    public var stockID = "kodak_vision3_250d"
    public var fullACES = true
    public var acesPeak = 1000
    public var neutralBalance = true
    public var strictADX = false
    public var lightboxNits: Float = 500
    public var texture = FilmTexture()
    public init() {}
}

public enum Pipeline: String, CaseIterable, Sendable { case lut = "LUT", parametric = "Parametric" }
public enum Gamut: String, CaseIterable, Sendable { case compress = "ACES 1.3 compress", clip = "Clip" }
public enum Tone: String, CaseIterable, Sendable { case reinhard = "Reinhard", clip = "Clip", rcm = "RCM DRT" }
public enum Pass: String, CaseIterable, Sendable { case one = "API-1", three = "App-0 + API-3" }
public enum Delivery: String, CaseIterable, Sendable {
    case ultraJPEG = "Ultra HDR JPEG"
    case appleJPEG = "Apple HDR JPEG"
    case appleHEIC = "Apple HDR HEIC"

    /// Near 1×, the system HEIC codec may decode the file as SDR or
    /// substitute default headroom. This floor is for the peak only.
    public var minimumPeak: Float { self == .appleHEIC ? 205 : referenceWhite }

    public var suffix: String { suffix(copy:1) }

    fileprivate func suffix(copy:Int) -> String {
        let version=copy>1 ? "_V\(copy)":""
        switch self {
        case .ultraJPEG: return "_uhdr\(version).jpg"
        case .appleJPEG: return "_applehdr\(version).jpg"
        case .appleHEIC: return "_applehdr\(version).heic"
        }
    }
}

public struct Output: Hashable, Sendable {
    public var delivery = Delivery.ultraJPEG
    /// Maximum pixel dimension after orientation. nil keeps the source size.
    public var longEdge: Int? = 3072
    public var quality = 95
    public var parallel = 4
    public var pipeline = Pipeline.lut
    public var mapScale = 1
    public var gamma: Float = 1
    public var peak: Float = 1000
    public var white: Float = 120
    public var tone = Tone.rcm
    public var adaptation: Float = 9
    public var gamut = Gamut.compress
    public var pass = Pass.one
    public var forceRGB = false
    public var grayBase = false
    public var mono = false
    public var overwrite = false
    public var verbose = false
    public init() {}
    public var rgbMetadata: Bool { forceRGB || grayBase }
    /// Preserve the user's UHDR options when switching formats. Core Image
    /// selects the gain-map range, size and encoding for Apple Adaptive HDR.
    public var resolved: Output {
        guard delivery != .ultraJPEG else { return self }
        var native = self
        if peak >= referenceWhite { native.peak=max(peak,delivery.minimumPeak) }
        native.mono = true
        native.grayBase = false
        native.forceRGB = false
        native.pass = .one
        native.gamma = 1
        native.mapScale = 1
        return native
    }
    public func dimensions(width: Int, height: Int) -> (width: Int, height: Int) {
        let longest = max(width,height)
        guard let limit = longEdge, limit > 0, limit < longest else { return (width,height) }
        // Round the shorter dimension to the nearest pixel, including odd sizes.
        func fit(_ value: Int) -> Int { max(1,(value*limit + longest/2)/longest) }
        return (fit(width),fit(height))
    }
    public func validate() throws {
        if let longEdge, !(1...65535).contains(longEdge) {
            throw DragonError("Enter a long edge from 1 to 65535 pixels.")
        }
        guard (0...100).contains(quality), (1...128).contains(mapScale), (1...8).contains(parallel)
        else { throw DragonError("Check quality, gain map scale and parallel jobs.") }
        guard gamma.isFinite, gamma > 0, Double(gamma) <= Double(UInt32.max),
              white.isFinite, white > 0, (delivery.minimumPeak...10000).contains(peak), (0.01...30).contains(adaptation)
        else { throw DragonError("Check the peak, white point, gamma and adaptation values.") }
        guard !(mono && rgbMetadata), !(grayBase && pass == .three)
        else { throw DragonError("A B&W base requires API-1 and RGB gain. Force RGB conflicts with mono.") }
    }
}

public struct Recipe: Equatable, Sendable {
    public var develop = Develop()
    public var film = Film()
    public var output = Output()
    public init() {}

    /// The name, the inspector and the encoder use the same effective recipe.
    /// Keep the user's stem (including dots) intact and reserve the suffix on
    /// volumes with a 255-byte filename limit.
    public func exportName(for source: URL, copy: Int = 1) -> String {
        let stem=source.deletingPathExtension().lastPathComponent
        let stock: String
        if film.enabled {
            let name=Stock.catalog.first { $0.id == film.stockID }?.name ?? film.stockID
            let parts=name.split { $0 == " " || $0 == "_" }
            let brand=parts.first?.lowercased()
            let words=parts.dropFirst(brand == "kodak" || brand == "fujifilm" ? 1:0)
            stock=words.joined(separator:"-").filter { $0.isLetter || $0.isNumber || $0 == "-" }
        } else {
            stock="PQ"
        }
        let o=output.resolved
        let gain=o.mono ? "monogainmap":"rgbgainmap"
        let tail="_\(stock)_\(gain)\(o.delivery.suffix(copy:copy))"
        let limit=255-tail.utf8.count
        if stem.utf8.count<=limit { return stem+tail }
        var prefix=""
        for character in stem {
            guard prefix.utf8.count+character.utf8.count<=limit else { break }
            prefix.append(character)
        }
        return prefix+tail
    }
}

/// Resolve against the current original, including when pasting across cameras.
public struct RAWDecoderInfo: Equatable, Sendable {
    public let supported: [String]
    public let automatic: String
    public let active: String

    init(make:String,model:String,system:String,supported:[String],requested:String?) {
        func compact(_ value:String) -> String {
            value.uppercased().filter { !$0.isWhitespace }
        }
        let maker=compact(make), name=compact(model)
        let fp2=(maker=="SIGMA" && (name=="FP2" || name=="SIGMAFP2")) ||
                (maker.isEmpty && name=="SIGMAFP2")
        self.supported=supported
        automatic=fp2 && supported.contains("8.dng") ? "8.dng":system
        if let requested,supported.contains(requested) {
            active=requested
        } else {
            active=automatic
        }
    }
}

public struct CameraInfo: Sendable {
    public let width: Int
    public let height: Int
    public let temperature: Float
    public let tint: Float
    public let baseline: Float
    public internal(set) var previewEV: Float?
    public let camera: String
    public let recoverySupported: Bool
    public internal(set) var decoders: RAWDecoderInfo?
    public internal(set) var lensSupport: LensSupport = .unavailable
    var lensProfile: LensProfile?
    public var matchesPeripheralLight: Bool { lensProfile?.lightReduction != nil }
    public var lensSource: String {
        guard let lensProfile else { return "Apple" }
        if lensProfile.embeddedWarp == nil { return "Lensfun" }
        return lensProfile.shading == nil ? "CR3" : "CR3 + Lensfun"
    }
    public var dimensions: String { "\(width) × \(height)" }
}

public enum Assets {
    public static let directory: URL = {
        let app = Bundle.main.resourceURL?.appendingPathComponent("Tables")
        if let app, FileManager.default.fileExists(atPath: app.appendingPathComponent("Stocks.json").path) { return app }
        #if SWIFT_PACKAGE
        // SwiftPM can produce a flat bundle or a macOS Contents/Resources bundle.
        let resources=Bundle.module.resourceURL?.appendingPathComponent("Tables")
        if let resources, FileManager.default.fileExists(atPath:resources.appendingPathComponent("Stocks.json").path) {
            return resources
        }
        return Bundle.module.bundleURL.appendingPathComponent("Tables")
        #else
        return app ?? Bundle.main.bundleURL
        #endif
    }()
}

typealias RGB = SIMD3<Float>
typealias HalfPixel = SIMD4<UInt16>

/// Keep the same half-float buffer format on both Mac architectures.
enum HalfBits {
    #if arch(x86_64)
    static let table:[Float] = {
        var source=Array(UInt16.min...UInt16.max)
        var table=[Float](repeating:0,count:65536)
        source.withUnsafeMutableBytes { input in
            table.withUnsafeMutableBytes { output in
                var from=vImage_Buffer(data:input.baseAddress,height:1,width:65536,rowBytes:131072)
                var to=vImage_Buffer(data:output.baseAddress,height:1,width:65536,rowBytes:262144)
                _ = vImageConvert_Planar16FtoPlanarF(&from,&to,0)
            }
        }
        return table
    }()
    static func read(_ value:UInt16) -> Float { table[Int(value)] }
    static func pack(_ value:RGB) -> HalfPixel {
        var input=SIMD4<Float>(value,1), result=HalfPixel.zero
        withUnsafeMutablePointer(to:&input) { src in
            withUnsafeMutablePointer(to:&result) { dst in
                var from=vImage_Buffer(data:src,height:1,width:4,rowBytes:16)
                var to=vImage_Buffer(data:dst,height:1,width:4,rowBytes:8)
                _ = vImageConvert_PlanarFtoPlanar16F(&from,&to,0)
            }
        }
        return result
    }
    #else
    static func read(_ value:UInt16) -> Float { Float(Float16(bitPattern:value)) }
    static func pack(_ value:RGB) -> HalfPixel {
        HalfPixel(Float16(value.x).bitPattern,Float16(value.y).bitPattern,Float16(value.z).bitPattern,0x3c00)
    }
    #endif
}
typealias BytePixel = SIMD4<UInt8>
let referenceWhite: Float = 203
let maxSignal: Float = 10000 / referenceWhite

extension SIMD3 where Scalar == Float {
    init(_ p: HalfPixel) { self.init(HalfBits.read(p.x), HalfBits.read(p.y), HalfBits.read(p.z)) }
    init(_ p: BytePixel) { self.init(Float(p.x), Float(p.y), Float(p.z)) }
    var half: HalfPixel { HalfBits.pack(self) }
    var byte: BytePixel {
        let v = simd_clamp(self, .zero, .one) * 255 + 0.5
        return BytePixel(UInt8(v.x), UInt8(v.y), UInt8(v.z), 255)
    }
    var positive: Self { simd_max(self, .zero) }
    var unit: Self { simd_clamp(self, .zero, .one) }
    var maxChannel: Float { Swift.max(x, Swift.max(y,z)) }
    func applying(_ f: (Float) -> Float) -> Self { Self(f(x), f(y), f(z)) }
}

func matrix(_ a: RGB, _ b: RGB, _ c: RGB) -> simd_float3x3 {
    simd_float3x3(rows: [a,b,c])
}

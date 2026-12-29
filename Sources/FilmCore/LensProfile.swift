import Foundation
import ImageIO
import simd

/// A profile is resolved from the current original, never copied with a grade.
/// The two calibrations can come from different sensor sizes.
struct LensProfile: Sendable {
    struct Polynomial: Sendable {
        let coefficients: SIMD3<Float>
        /// Ratio of the image's sensor diagonal to the calibration diagonal.
        let coverage: Float
    }

    let name: String
    let distortion: Polynomial?
    let shading: Polynomial?
    private(set) var managedShading = false
    private(set) var embeddedWarp: CanonLensMetadata.Warp?
    private(set) var peripheralLight: PeripheralLight?
    var lightReduction: Float?

    var support: LensSupport {
        let canWarp = embeddedWarp != nil || distortion != nil
        if managedShading && !canWarp { return .managed }
        return .profile(name:name, distortion:canWarp, shading:shading != nil || lightReduction != nil,
                        managedShading:managedShading && lightReduction == nil)
    }

    struct Entry: Decodable {
        let names: [String]
        let crop: Float
        // Sorted rows [focal, a, b, c] and [focal, f-number, k1, k2, k3].
        let distortion: [[Float]]
        let shading: [[Float]]
    }

    static let entries: [Entry] = {
        let url=Assets.directory.appendingPathComponent("CanonLenses.json")
        guard let data=try? Data(contentsOf:url),
              let entries=try? JSONDecoder().decode([Entry].self,from:data) else { return [] }
        return entries
    }()

    // Preserve model generations, focal ranges and aperture values. Do not
    // match on lens ID alone (shared by some first- and third-party lenses).
    private static func key(_ model:String) -> String {
        var name=model.uppercased().trimmingCharacters(in:.whitespacesAndNewlines)
        if name.hasPrefix("CANON ") { name.removeFirst(6) }
        return name.filter { $0.isLetter || $0.isNumber || $0=="." || $0=="-" }
    }

    private static let index: [String:[Entry]] = {
        var result=[String:[Entry]]()
        for entry in entries {
            for name in Set(entry.names.map(key)) {
                result[name,default:[]].append(entry)
            }
        }
        return result.mapValues { $0.sorted { $0.crop > $1.crop } }
    }()

    static func match(properties:[AnyHashable:Any], size:CGSize, extension ext:String, url:URL? = nil) -> LensProfile? {
        // Restrict vendor profiles to original Canon containers. A converted
        // DNG may have applied geometric opcodes before reaching this point.
        guard ["cr2","cr3"].contains(ext.lowercased()),
              let tiff=properties[kCGImagePropertyTIFFDictionary as String] as? [String:Any],
              (tiff[kCGImagePropertyTIFFMake as String] as? String)?.uppercased()=="CANON",
              let exif=properties[kCGImagePropertyExifDictionary as String] as? [String:Any] else { return nil }
        let aux=properties[kCGImagePropertyExifAuxDictionary as String] as? [String:Any]
        let canon=properties[kCGImagePropertyMakerCanonDictionary as String] as? [String:Any]
        let names=[exif[kCGImagePropertyExifLensModel as String],aux?[kCGImagePropertyExifAuxLensModel as String],
                   canon?[kCGImagePropertyMakerCanonLensModel as String]]
        func number(_ id:CFString) -> Float? { (exif[id as String] as? NSNumber)?.floatValue }
        guard let resolution=number(kCGImagePropertyExifFocalPlaneXResolution), resolution>0,
              let unit=number(kCGImagePropertyExifFocalPlaneResolutionUnit) else { return nil }
        let mm:Float
        switch unit {
        case 2: mm=25.4
        case 3: mm=10
        case 4: mm=1
        case 5: mm=0.001
        default: return nil
        }
        // Use the *native* active width, not the rendered preview size or
        // camera model. A full-frame EOS can capture a 1.6× crop in camera.
        let width=Float(max(size.width,size.height)), height=Float(min(size.width,size.height))
        guard height>0, abs(width/height-1.5)<0.04 else { return nil }
        let crop=36*resolution/(width*mm)
        guard (0.95...1.72).contains(crop) else { return nil }
        let labels=names.compactMap { $0 as? String }
        var fallback: LensProfile?
        if let name=labels.first(where:{index[key($0)] != nil}),
           let focal=number(kCGImagePropertyExifFocalLength) {
            fallback=match(name:name,crop:crop,focal:focal,aperture:number(kCGImagePropertyExifFNumber))
        }
        guard ext.lowercased()=="cr3", let url, let record=CanonLensMetadata.read(url) else { return fallback }
        // CTMD radii are in 1/175 mm. Keep the physical size across preview
        // decodes, orientation changes and in-camera sensor crops.
        let units=175*mm/resolution
        let warp=record.distortion.flatMap {
            CanonLensMetadata.Warp($0,halfDiagonal:hypot(width,height)*0.5*units,shortSide:height*0.5*units)
        }
        guard warp != nil || fallback != nil else { return nil }
        let managed=record.illumination != nil
        return LensProfile(name:fallback?.name ?? labels.first ?? "Canon",
                           distortion:warp == nil ? fallback?.distortion : nil,
                           shading:managed ? nil : fallback?.shading, managedShading:managed,
                           embeddedWarp:warp,
                           peripheralLight:record.illumination.flatMap { PeripheralLight($0,crop:crop) })
    }

    static func match(name:String,crop:Float,focal:Float,aperture:Float?) -> LensProfile? {
        guard (0.95...1.72).contains(crop), focal.isFinite, focal>0,
              let profiles=index[key(name)] else { return nil }
        var warp:Polynomial?, falloff:Polynomial?
        for p in profiles where p.crop <= crop*1.04 {
            let scale=min(1,p.crop/crop)
            if warp==nil, let c=interpolate(p.distortion,at:focal) {
                warp=Polynomial(coefficients:c,coverage:scale)
            }
            if falloff==nil, let f=aperture, f.isFinite, f>0 {
                let groups=Dictionary(grouping:p.shading,by:{$0[0]})
                let points=groups.keys.sorted().compactMap { mm -> [Float]? in
                    let row=groups[mm]!.map { Array($0.dropFirst()) }
                    guard let c=interpolate(row,at:f,extend:true) else { return nil }
                    return [mm,c.x,c.y,c.z]
                }
                if let c=interpolate(points,at:focal) {
                    falloff=Polynomial(coefficients:c,coverage:scale)
                }
            }
        }
        guard warp != nil || falloff != nil else { return nil }
        return LensProfile(name:name,distortion:warp,shading:falloff)
    }

    private static func interpolate(_ points:[[Float]],at x:Float,extend:Bool=false) -> SIMD3<Float>? {
        guard let first=points.first, let last=points.last,
              extend || (x>=first[0]*0.98 && x<=last[0]*1.02) else { return nil }
        func vector(_ row:[Float]) -> SIMD3<Float> { [row[1],row[2],row[3]] }
        guard let i=points.firstIndex(where:{$0[0]>=x}) else { return vector(last) }
        if i==0 { return vector(first) }
        let lo=points[i-1], hi=points[i]
        let t=(x-lo[0])/(hi[0]-lo[0])
        return vector(lo)+(vector(hi)-vector(lo))*t
    }
}

/// The Apple RAW switch is atomic. A fixed illumination correction may
/// also coexist with a separately adjustable geometry profile.
public enum LensSupport: Equatable, Sendable {
    case unavailable
    case apple
    /// The decoder reports correction on but does not support changing it.
    case managed
    case profile(name:String, distortion:Bool, shading:Bool, managedShading:Bool = false)

    public var canToggle: Bool {
        switch self {
        case .apple, .profile: return true
        case .unavailable, .managed: return false
        }
    }

    static func native(supported:Bool,enabled:Bool) -> LensSupport {
        if supported { return .apple }
        return enabled ? .managed : .unavailable
    }
}

extension LensProfile {
    /// Inverse mapping from an ideal image point to the distorted source.
    /// PTLens radii use half the *calibration* frame height. The PA model
    /// instead measures the original source radius in half diagonals.
    func parameters(width:Int,height:Int,develop d:Develop) -> [SIMD4<Float>]? {
        guard d.lensCorrection else { return nil }
        let warp=d.correctDistortion ? distortion:nil
        let embedded=d.correctDistortion ? embeddedWarp:nil
        let light=d.correctVignetting ? shading:nil
        let reduction=d.correctVignetting ? lightReduction:nil
        guard embedded != nil || warp != nil || light != nil || reduction != nil else { return nil }
        let w=Float(width), h=Float(height)
        let halfDiagonal=hypot(w,h)*0.5
        let norm=(warp?.coverage ?? 0)*hypot(Float(1.5),1)/halfDiagonal
        let coeff=warp?.coefficients ?? .zero
        let scale=Self.inscribedScale(width:w,height:h,norm:norm,coeff:coeff)
        var p:[SIMD4<Float>] = [[w,h,scale,norm],SIMD4(coeff,1-coeff.sum()),
                SIMD4(light?.coefficients ?? .zero,(light?.coverage ?? 0)/halfDiagonal),.zero]
        // Uniform lookup keeps the Metal constants below setBytes' 4 KiB
        // limit. Pixels are still sampled just once, in scene-linear light.
        if embedded != nil || reduction != nil {
            let steps=192
            p[3]=[1/halfDiagonal,Float(steps),embedded == nil ? 0:1,reduction == nil ? 0:1]
            for i in 0...steps {
                let radius=Float(i)/Float(steps)
                let inverseGain=exp2f((peripheralLight?.gainEV(radius) ?? 0)*(reduction ?? 0))
                p.append([embedded?.factor(at:radius) ?? 1,inverseGain,0,0])
            }
        }
        return p
    }

    // Check the whole perimeter, not just the corners. Along an edge the
    // largest radial multiplier can also be inside the interval (moustache).
    static func inscribedScale(width:Float,height:Float,norm:Float,coeff:SIMD3<Float>) -> Float {
        if norm==0 { return 1 }
        let lo=(min(width,height)-1)*0.5*norm
        let hi=hypot(width-1,height-1)*0.5*norm
        let a=coeff.x, b=coeff.y, c=coeff.z, d=1-coeff.sum()
        func factor(_ r:Float) -> Float { ((a*r+b)*r+c)*r+d }
        var critical=[Float]()
        if a != 0 {
            let disc=b*b-3*a*c
            if disc>=0 { critical=[(-b+sqrt(disc))/(3*a),(-b-sqrt(disc))/(3*a)] }
        } else if b != 0 { critical=[-c/(2*b)] }
        func fits(_ s:Float) -> Bool {
            let l=lo*s, h=hi*s
            var peak=max(factor(l),factor(h))
            for r in critical where r>l && r<h { peak=max(peak,factor(r)) }
            return s*peak<=1
        }
        if fits(1) { return 1 }
        var left:Float=0, right:Float=1
        for _ in 0..<22 {
            let m=(left+right)/2
            if fits(m) { left=m } else { right=m }
        }
        return left
    }
}

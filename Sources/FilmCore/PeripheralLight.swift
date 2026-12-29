import Foundation
import simd

/// Measure only the *excess* radial gain in an Apple RAW decode. The camera
/// JPEG supplies comparisons between equally bright patches, never pixels,
/// a response curve, or a replacement exposure for the developed image.
struct PeripheralLight: Sendable {
    let curve: CanonLensMetadata.Curve
    let extent: Float

    init?(_ curve: CanonLensMetadata.Curve, crop: Float) {
        // On the tested full-frame Apple RAW decoders the gain follows the
        // CTMD light table out to about 4096 at the source corner. This is
        // distinct from the physical radius used by the distortion table.
        extent = 4096 / crop
        guard let end = curve.points.last, end.x >= extent, end.y >= 0.05,
              zip(curve.points,curve.points.dropFirst()).allSatisfy({ $0.y >= $1.y }) else { return nil }
        self.curve = curve
    }

    func gainEV(_ radius: Float) -> Float {
        -log2f(curve.value(at:radius*extent))
    }

    private struct Patch {
        let gain: Float
        let difference: Float
    }

    private struct Band {
        var inner = [Patch]()
        var outer = [Patch]()

        func slope() -> Float? {
            guard inner.count >= 3, outer.count >= 3 else { return nil }
            func median(_ patches:[Patch], _ field:KeyPath<Patch,Float>) -> Float {
                let a = patches.map { $0[keyPath:field] }.sorted()
                return (a[(a.count-1)/2]+a[a.count/2])*0.5
            }
            let delta = median(outer, \.gain) - median(inner, \.gain)
            guard delta >= 0.35 else { return nil }
            return (median(outer, \.difference) - median(inner, \.difference)) / delta
        }
    }

    /// Return one strength for the entire frame. Require agreement across
    /// brightness bands and both halves of the long dimension.
    func estimate(scene:[SIMD4<Float>], preview:[SIMD4<Float>], width:Int, height:Int,
                  warp:CanonLensMetadata.Warp) -> Float? {
        guard (96...640).contains(width), (96...640).contains(height),
              scene.count == width*height, preview.count == scene.count else { return nil }
        let center = SIMD2(Float(width-1),Float(height-1))*0.5
        let diagonal = hypot(Float(width),Float(height))*0.5
        let weights = SIMD4<Float>(0.26270021,0.67799807,0.05930172,0)
        // Average smooth 5×5 patches to reject noise, stars and sharp edges
        // that can move slightly between the preview and the RAW.
        func mean(_ image:[SIMD4<Float>], _ x:Int, _ y:Int) -> Float? {
            guard x>=2, y>=2, x<width-2, y<height-2 else { return nil }
            var sum=SIMD4<Float>.zero, squares:Float=0
            for row in (y-2)...(y+2) {
                let index=row*width+x
                for i in (index-2)...(index+2) {
                    let p=image[i], l=dot(p,weights)
                    sum+=p
                    squares+=l*l
                }
            }
            let rgb=sum/25, luma=dot(rgb,weights)
            guard luma>0.002, luma.isFinite, min(rgb.x,rgb.y,rgb.z)>0.3*luma,
                  max(rgb.x,rgb.y,rgb.z)<0.94, squares/25 < 1.06*luma*luma else { return nil }
            return luma
        }
        var halves=Array(repeating:Array(repeating:Band(),count:28),count:2)
        for y in stride(from:2,to:height-2,by:5) {
            for x in stride(from:2,to:width-2,by:5) {
                let v=SIMD2(Float(x),Float(y))-center
                let r=length(v)/diagonal
                guard r<0.955 else { continue }
                let k=warp.factor(at:r), source=v*k+center
                let radius=r*k
                guard radius<0.48 || radius>0.68,
                      let display=mean(preview,x,y), display>=1/128.0, display<0.65,
                      let raw=mean(scene,Int(source.x.rounded()),Int(source.y.rounded())) else { continue }
                let side=(width>=height ? v.x:v.y)<0 ? 0:1
                let band=Int(floorf(log2f(display)*4))+28
                let p=Patch(gain:gainEV(radius),difference:log2f(raw/display))
                if radius<0.48 { halves[side][band].inner.append(p) }
                else { halves[side][band].outer.append(p) }
            }
        }
        var estimates=[Float]()
        for half in halves {
            let slopes=half.compactMap { $0.slope() }.sorted()
            let n=slopes.count
            guard n>=4, slopes[3*n/4]-slopes[n/4]<0.25 else { return nil }
            estimates.append((slopes[(n-1)/2]+slopes[n/2])*0.5)
        }
        let strength=(estimates[0]+estimates[1])*0.5
        guard abs(estimates[0]-estimates[1])<0.18, (0.12...1.1).contains(strength) else { return nil }
        // Leave part of the native lift intact. Limit the whole curve's
        // amplitude instead of clipping the corners at a fixed radius.
        return min(strength,0.8,2/max(0.01,gainEV(1)))
    }
}

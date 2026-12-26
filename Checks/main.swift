import CoreImage
import CoreVideo
import FilmCore
import Foundation
import ImageIO

// Runs the real Metal kernels, the JPEG writer and the OS HDR decoder.
// Test targets are synthetic linear values. Optional camera files exercise the native RAW decoder.
typealias RGB = SIMD3<Float>
func check(_ ok: @autoclosure () -> Bool,_ message:String) throws {
    if !ok() { throw DragonError("FAIL · "+message) }
}
func distance(_ a:RGB,_ b:RGB)->Float {
    max(abs(a.x-b.x),abs(a.y-b.y),abs(a.z-b.z))
}
let out=URL(fileURLWithPath:".build/Verification",isDirectory:true)
let p3=CGColorSpace(name:CGColorSpace.extendedLinearDisplayP3)!
let context=CIContext(options:[.workingColorSpace:p3,.workingFormat:CIFormat.RGBAf,.cacheIntermediates:false])
let levels:[Float]=[0.01,0.05,0.18,0.50,1,2,3,4.9]
func read(_ data:Data,_ width:Int,_ height:Int,options o:Output) throws -> CIImage {
    guard let source=CGImageSourceCreateWithData(data as CFData,nil),
          let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],
          let ci=CIImage(data:data,options:[.expandToHDR:true,.toneMapHDRtoSDR:false])
    else { throw DragonError("Unreadable Ultra HDR file") }
    try check((props[kCGImagePropertyPixelWidth as String] as? Int)==width && Int(ci.extent.height)==height,"base dimensions")
    let aux=CGImageSourceCopyAuxiliaryDataInfoAtIndex(source,0,kCGImageAuxiliaryDataTypeISOGainMap)
    try check(aux != nil,"missing ISO gain map")
    try check(abs(ci.contentHeadroom-o.peak/203)<0.004,"decoded headroom \(ci.contentHeadroom) for \(o.delivery), expected \(o.peak / 203)")
    if o.delivery != .ultraJPEG {
        let description=(aux as? [String:Any])?[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String:Any]
        try check((description?["PixelFormat"] as? UInt32)==kCVPixelFormatType_OneComponent8,"Apple mono map")
        try check(CGImageSourceGetType(source) as String? == (o.delivery == .appleHEIC ? "public.heic":"public.jpeg"),"native type")
        return ci
    }
    let markers=["hdrgm:Version","Container:Directory","hdrgm:GainMapMax","MPF\0","ICC_PROFILE\0"]
    for marker in markers { try check(data.range(of:Data(marker.utf8)) != nil,"missing \(marker)") }
    guard let split=data.range(of:Data([0xff,0xd9,0xff,0xd8])),
          let block=data.range(of:Data("urn:iso:std:iso:ts:21496:-1\0".utf8),options:.backwards),
          let map=CGImageSourceCreateWithData(data.suffix(from:split.upperBound-2) as CFData,nil),
          let desc=CGImageSourceCopyPropertiesAtIndex(map,0,nil) as? [String:Any] else {
        throw DragonError("Missing secondary JPEG")
    }
    try check(block.lowerBound>split.upperBound,"missing secondary ISO marker")
    try check(data[block.upperBound+4] == (o.rgbMetadata ? 0xc0:0x40),"ISO channel flags")
    try check((desc[kCGImagePropertyPixelWidth as String] as? Int)==max(1,width/o.mapScale),"map width")
    try check((desc[kCGImagePropertyPixelHeight as String] as? Int)==max(1,height/o.mapScale),"map height")
    try check((desc[kCGImagePropertyColorModel as String] as? String)==(o.mono ? "Gray":"RGB"),"gain JPEG channels")
    return ci
}
func row(_ image:CIImage,y:Int) -> [RGB] {
    let w=Int(image.extent.width)
    var pixels=[SIMD4<Float>](repeating:.zero,count:w)
    context.render(image,toBitmap:&pixels,rowBytes:16*w,bounds:CGRect(x:0,y:y,width:w,height:1),format:.RGBAf,colorSpace:p3)
    return pixels.map { RGB($0.x,$0.y,$0.z) }
}

func math() throws {
    try check(Stock.catalog.count==21 && Stock.catalog.filter(\.monochrome).count==1 && Stock.catalog.filter{!$0.negative}.count==4,"film stock catalog")
    for x in levels+[10,40] {
        try check(abs(ColorMath.fromPQ(ColorMath.pq(x))-x)<x*0.00015,"PQ round trip")
    }
    try check(abs(ColorMath.pq(1000/203)-0.7518271)<0.00002,"PQ 1000 nits")
    try check(distance(Academy.decode(RGB(repeating:445)),RGB(repeating:0.18))<0.00001,"ADX10 gray")
    try check(Academy.adx10(RGB(repeating:2),strict:false).x>1023,"extended ADX")
    try check(Academy.adx10(RGB(repeating:2),strict:true).x==1023,"integer ADX")
    for (n,gray) in [(500,13.193),(1000,14.512),(2000,15.747),(4000,16.824)] {
        let result=try Academy.output(RGB(repeating:0.18),peak:n)*203
        try check(distance(result,RGB(repeating:Float(gray)))<0.025,"ACES 2 18% gray at \(n) nit")
        print("ACES 2 \(n) nit · middle gray",result.y)
    }
    var bad=Output()
    bad.mono=true; bad.grayBase=true
    try check((try? bad.validate()) == nil,"refuse gray mono")
    bad.mono=false; bad.pass = .three
    try check((try? bad.validate()) == nil,"refuse gray App-0")
    bad.grayBase=false; bad.mono=true; bad.forceRGB=true
    try check((try? bad.validate()) == nil,"refuse mono with RGB metadata")
}
func exportNames() throws {
    var r=Recipe()
    let source=URL(fileURLWithPath:"FP_01556.DNG")
    try check(r.exportName(for:source)=="FP_01556_PQ_rgbgainmap_uhdr.jpg","default file name")
    r.output.mono=true
    try check(r.exportName(for:source)=="FP_01556_PQ_monogainmap_uhdr.jpg","mono file name")
    r.film.enabled=true
    try check(r.exportName(for:source)=="FP_01556_Vision3-250D_monogainmap_uhdr.jpg","negative file name")
    var names=Set<String>()
    for stock in Stock.catalog {
        r.film.stockID=stock.id
        let name=r.exportName(for:source)
        try check(names.insert(name).inserted && !name.contains(" "),"ambiguous film tag \(name)")
    }
    r.film.stockID=Stock.silverPush.id
    try check(r.exportName(for:source)=="FP_01556_Silver-Push_monogainmap_uhdr.jpg","silver file name")
    r.film.stockID="fujifilm_provia_100f"
    r.output.mono=false
    r.output.delivery = .appleHEIC
    try check(r.exportName(for:source,copy:2)=="FP_01556_Provia-100F_monogainmap_applehdr_V2.heic","HEIC effective gain map")
    r.film.enabled=false
    r.output.delivery = .appleJPEG
    let dotted=URL(fileURLWithPath:"日落.001.dng")
    try check(r.exportName(for:dotted)=="日落.001_PQ_monogainmap_applehdr.jpg","Apple JPEG file name")
    let long=URL(fileURLWithPath:String(repeating:"照",count:83)+".dng")
    try check(r.exportName(for:long).utf8.count<=255 && r.exportName(for:long,copy:2) != r.exportName(for:long),"long file name")
    for delivery in Delivery.allCases {
        r.output.delivery=delivery
        let name=r.exportName(for:long,copy:103)
        try check(name.utf8.count<=255 && name.hasSuffix(delivery == .appleHEIC ? "_V103.heic":"_V103.jpg"),
                  "versioned suffix on long UTF-8 name")
    }
    print("Export names · \(names.count) unique film names, PQ, RGB, mono, Apple JPEG and HEIC")
}
func tonalControls(_ engine:Renderer) throws {
    let ramp=try engine.target(width:1201,height:16) { x,_ in
        RGB(repeating:0.184*exp2f(Float(x-600)/100))
    }
    var r=Recipe()
    r.develop.useOOTF=false
    r.output.pipeline = .parametric
    let base=try engine.develop(ramp,recipe:r)
    for key in [\Develop.shadowEV,\Develop.midGrayEV,\Develop.highlightEV].enumerated() {
        var adjusted=r
        adjusted.develop[keyPath:key.element]=1
        let frame=try engine.develop(ramp,recipe:adjusted)
        for (i,x) in [0,600,1200].enumerated() {
            let gain=frame.hdrValue(x:x,y:0).y/base.hdrValue(x:x,y:0).y
            try check(abs(gain-(i==key.offset ? 2:1))<0.003,"tone anchor gain")
        }
    }
    for limit:Float in [-2,2] {
        var adjusted=r
        adjusted.develop.shadowEV=limit
        adjusted.develop.midGrayEV = -limit
        adjusted.develop.highlightEV=limit
        let frame=try engine.develop(ramp,recipe:adjusted)
        var last:Float=0
        for x in 0...1200 {
            let v=frame.hdrValue(x:x,y:2).y
            try check(v.isFinite && v>=last,"reversal in tonal ramp")
            last=v
        }
    }
    // Equal offsets must match one global exposure on every path, including the
    // texture kernels which receive either raw scene light or halated exposure.
    let strip=try engine.target(width:256,height:48) { x,_ in
        RGB(0.8,0.4,0.2)*exp2f(Float(x-128)/22)
    }
    for (film,halo,grain) in [(false,false,false),(true,false,false),(true,false,true),(true,true,true)] {
        var manual=Recipe()
        manual.develop.ev=1
        manual.film.enabled=film
        manual.film.texture.halation=halo
        manual.film.texture.grain=grain
        var adjusted=manual
        adjusted.develop.ev=0
        adjusted.develop.shadowEV=1
        adjusted.develop.midGrayEV=1
        adjusted.develop.highlightEV=1
        let a=try engine.develop(strip,recipe:manual)
        let b=try engine.develop(strip,recipe:adjusted)
        for x in 0..<256 {
            try check(a.hdrValue(x:x,y:22)==b.hdrValue(x:x,y:22),"tone exposure applied twice")
        }
    }
    print("Tonal ranges · anchor gains, monotonicity and single application PASS")
}

func synthetic(_ engine:Renderer) throws {
    let input=try engine.target(width:1024,height:256) { x,y in
        let level=levels[x/128]
        return y<128 ? RGB(repeating:level) : RGB(0.80,0.42,0.25)*level
    }
    var cases=[(String,Recipe)]()
    for i in 0..<8 {
        var r=Recipe()
        r.develop.useOOTF=false // isolate the encoder from scene rendering
        switch i {
        case 0: r.output.tone = .reinhard
        case 1: r.output.forceRGB=true; r.output.gamma=1.35
        case 2: r.output.mono=true; r.output.tone = .rcm; r.output.mapScale=2
        case 3: r.output.grayBase=true; r.output.pipeline = .parametric
        case 4: r.output.tone = .clip; r.output.gamut = .clip; r.output.mapScale=4
        case 5: r.output.pass = .three; r.output.gamma=0.8
        case 6: r.output.pass = .three; r.output.mono=true; r.output.mapScale=2
        case 7: r.output.pipeline = .parametric; r.output.tone = .rcm; r.output.adaptation=12
        default: break
        }
        cases.append((["RGB","ForceRGB","Mono","BW","Clip","API3","API3Mono","RCM"][i],r))
    }
    for (name,r) in cases {
        try autoreleasepool {
            let frame=try engine.develop(input,recipe:r)
            let result=try engine.encode(frame)
            let file=out.appendingPathComponent(name+".jpg")
            try result.write(to:file,overwrite:true)
            try check((try? result.write(to:file,overwrite:false)) == nil,"overwrite protection")
            let ci=try read(result.data,frame.width,frame.height,options:r.output)
            let neutral=row(ci,y:191), color=row(ci,y:63)
            var gray=[Float](),worst:Float=0
            for (i,level) in levels.enumerated() {
                let x=i*128+64
                let ref=frame.hdrValue(x:x,y:64)
                let chroma=frame.hdrValue(x:x,y:192)
                try check(distance(ref,RGB(repeating:level))<max(0.00003,level*0.001),"unmapped HDR \(name)")
                let err=distance(ref,neutral[x])/max(0.1,level)
                let colorErr=distance(chroma,color[x])/max(0.1,chroma.x)
                worst=max(worst,err,colorErr)
                gray.append(neutral[x].x)
                if r.output.grayBase {
                    let base=frame.baseValue(x:x,y:192)
                    try check(base.x==base.y && base.y==base.z,"neutral SDR")
                }
            }
            print(name,"· native gray",gray,"· maximum normalized patch error",worst)
            try check(zip(gray,gray.dropFirst()).allSatisfy(<),"monotonic highlight ramp \(name)")
            try check(worst < 0.075,"native color recovery \(name) · \(worst)")
        }
    }
    var r=Recipe()
    r.develop.useOOTF=false
    r.develop.ev=1
    let plus=try engine.develop(input,recipe:r)
    try check(abs(plus.hdrValue(x:704,y:30).x-4)<0.01,"one EV must be exactly one stop")
    r.develop.ev=0
    r.develop.useOOTF=true
    let original=try engine.develop(input,recipe:r)
    r.output.grayBase=true
    r.output.tone = .clip
    r.output.white=70
    let changed=try engine.develop(input,recipe:r)
    for y in [64,192] {
        for x in stride(from:64,to:1024,by:128) {
            try check(original.hdrValue(x:x,y:y)==changed.hdrValue(x:x,y:y),"SDR settings leaked into HDR")
        }
    }
    try check(original.baseValue(x:320,y:192) != changed.baseValue(x:320,y:192),"SDR settings ignored")
    r.output=Output()
    let odd=try engine.target(width:511,height:317) { _,_ in RGB(repeating:0.5) }
    r.output.mapScale=128; r.output.quality=0
    let tiny=try engine.encode(engine.develop(odd,recipe:r))
    _=try read(tiny.data,511,317,options:r.output)
    r.output=Output()
    r.output.quality=100
    for format in Delivery.allCases {
        r.output.delivery=format
        for peak:Float in [203,204,205,2000,10000] {
            r.output.peak=peak
            let encoded=try engine.encode(engine.develop(input,recipe:r))
            let expected=max(peak,format == .appleHEIC ? 205:203)/203
            let ci=try read(encoded.data,1024,256,options:r.output.resolved)
            let proof=try encoded.displayImages()
            try check(abs(ci.contentHeadroom-expected)<0.004 && abs(encoded.fileHeadroom-expected)<0.004,
                      "wrong file headroom at display limits")
            try check(proof.hdr.contentHeadroom>1,"proof lost HDR")
        }
    }
    r.output=Output()
    r.film.enabled=true
    for stock in Stock.catalog {
        r.film.stockID=stock.id; r.film.fullACES=true
        let film=try engine.develop(input,recipe:r)
        let values=(0..<8).map { film.hdrValue(x:$0*128+64,y:64).y }
        print(stock.name,values)
        try check(values.allSatisfy { $0.isFinite && $0>=0 } && values.last! > values.first!,stock.name)
        if stock.id=="kodak_vision3_250d" {
            var analytic=r
            analytic.output.pipeline = .parametric
            let linearP3=try engine.develop(input,recipe:analytic)
            for x in stride(from:64,to:1024,by:128) {
                let ref=linearP3.hdrValue(x:x,y:64)
                try check(distance(ref,film.hdrValue(x:x,y:64))<max(0.0005,0.003*ref.y),"PQ output parity")
            }
        }
        if !stock.negative || stock.id=="kodak_vision3_250d" {
            r.film.fullACES=false
            let linear=try engine.develop(input,recipe:r)
            let same=linear.hdrValue(x:320,y:64)==film.hdrValue(x:320,y:64)
            try check(same != stock.negative,"ACES branching · "+stock.name)
        }
    }
}
func filmBalance(_ engine:Renderer) throws {
    // Sample between calibration knots, including different colors at the
    // same exposure. Space the two colors apart so the MTF kernel sees one ramp at a time.
    let stops=Array(-96...128)
    let ramp=try engine.target(width:stops.count,height:32) { x,y in
        let level=Float(0.184)*exp2f(Float(stops[x])/16)
        return y<16 ? RGB(repeating:level) : RGB(1.18,1,0.82)*level
    }
    func spread(_ v:RGB) -> Float {
        let y=0.22897456*v.x + 0.69173852*v.y + 0.07928691*v.z
        return (v.max()-v.min())/max(0.0001,y)
    }
    // A 35 mm frame at approximately 6K. Stay away from the transitions
    // between patches so the red reflection isn't mistaken for a cast.
    let patches=try engine.target(width:14*432,height:96) { x,_ in
        RGB(repeating:0.184*exp2f(Float(x/432-5)))
    }
    var r=Recipe()
    r.film.enabled=true
    r.output.longEdge=nil // Sample the original 432-pixel patches.
    r.output.delivery = .appleHEIC
    try check(r.film.neutralBalance,"gray balance defaults on")
    var worst:Float=0, textured:Float=0
    for stock in Stock.catalog {
        r.film.stockID=stock.id
        r.film.texture=FilmTexture()
        r.film.fullACES=true
        let spatial=try engine.develop(patches,recipe:r)
        for ev in 0...8 {
            var sum=SIMD3<Double>.zero
            for y in 0..<96 {
                for x in 152..<280 { sum+=SIMD3<Double>(spatial.hdrValue(x:(ev+5)*432+x,y:y)) }
            }
            let error=spread(RGB(sum/12288))
            try check(error < (ev==0 ? 0.04 : 0.02),"grain bias · \(stock.name) · +\(ev) EV")
            if ev>=1 { textured=max(textured,error) }
        }
        r.film.texture.grain=false
        r.film.texture.halation=false
        for aces in stock.negative ? [true,false] : [false] {
            r.film.fullACES=aces
            let frame=try engine.develop(ramp,recipe:r)
            var previous:Float=0
            for (x,stop) in stops.enumerated() {
                let v=frame.hdrValue(x:x,y:8)
                let error=spread(v)
                try check(v.min()>=0 && v.max().isFinite && error<0.005,"gray ramp · \(stock.name) · \(stop)/16 EV")
                let base=frame.baseValue(x:x,y:8)
                try check(base.max()-base.min()<=1.01/255,"SDR gray · "+stock.name)
                try check(v.y+max(0.00001,0.003*previous)>=previous,"highlight reversal · "+stock.name)
                previous=v.y
                worst=max(worst,error)
            }
            let warm=frame.hdrValue(x:96,y:24)
            if stock.monochrome {
                try check(spread(warm)<0.001,"black and white film tint")
            } else { try check(warm.x>warm.z*1.05,"intentional color lost · "+stock.name) }
        }
        if stock.monochrome { continue }
        if ["kodak_portra_160","fujifilm_c200"].contains(stock.id) {
            // Shift the ramp with the EV control and verify the exported
            // highlights after the system has reconstructed the gain map.
            var proof=r
            proof.develop.ev=2
            proof.film.fullACES=true
            let chart=try engine.target(width:768,height:128) { x,_ in
                RGB(repeating:0.184*exp2f(Float(x/128)))
            }
            for delivery in Delivery.allCases {
                proof.output.delivery=delivery
                let file=try engine.encode(engine.develop(chart,recipe:proof))
                let pixels=try row(read(file.data,768,128,options:proof.output.resolved),y:64)
                let samples=(0..<6).map { pixels[$0*128+64] }
                try check(samples.allSatisfy { spread($0)<0.02 } &&
                          zip(samples,samples.dropFirst()).allSatisfy { $0.y<$1.y },
                          "encoded highlights · \(stock.name) · \(delivery)")
            }
        }
        r.film.neutralBalance=false
        let original=try engine.develop(ramp,recipe:r)
        try check([64,96,128,160].contains { spread(original.hdrValue(x:$0,y:8))>0.01 },
                  "gray bypass · "+stock.name)
        r.film.neutralBalance=true
    }
    print("Neutral ramp · max RGB spread / Y",worst,"· textured highlights",textured)
}
func highlightColor(_ engine:Renderer) throws {
    func luma(_ v:RGB) -> Float { v.x*0.22897456+v.y*0.69173852+v.z*0.07928691 }
    let lights=try engine.target(width:513,height:64) { x,y in
        let row=y/16
        let t=Float(x)/512
        switch row {
        case 0: return RGB(4,2.4,-0.4+1.6*t) // crosses the spectral table boundary
        case 1: return RGB(1,0.38,0.88)*(0.05+4*t)
        case 2: return RGB(0.45,0.82,1.6)*(0.05+4*t)
        default: return RGB(repeating:4*t)
        }
    }
    var r=Recipe()
    r.film.texture.halation=false
    r.film.texture.grain=false
    r.develop.useOOTF=false
    for pipeline in Pipeline.allCases {
        r.output.pipeline=pipeline
        r.output.gamut = .clip
        let plain=try engine.develop(lights,recipe:r)
        r.output.gamut = .compress
        let soft=try engine.develop(lights,recipe:r)
        for row in 1...2 {
            let a=plain.hdrValue(x:400,y:row*16+8), b=soft.hdrValue(x:400,y:row*16+8)
            // The chosen samples are inside both gamuts and below the AP1 knee.
            try check(abs(luma(a)-luma(b))<0.005,"P3 chroma changed luminance")
            try check(b.max()-b.min() < (a.max()-a.min())*0.9,"highlight saturation")
            let da=(a-luma(a))/(a.max()-a.min()), db=(b-luma(b))/(b.max()-b.min())
            try check(distance(da,db)<0.005,"highlight hue")
        }
    }
    r.develop.useOOTF=true
    for stock in ["","kodak_vision3_250d","fujifilm_provia_100f"] {
        r.film.enabled = !stock.isEmpty
        if r.film.enabled { r.film.stockID=stock }
        r.output.pipeline = .parametric
        let analytic=try engine.develop(lights,recipe:r)
        r.output.pipeline = .lut
        let lut=try engine.develop(lights,recipe:r)
        for row in 0...3 {
            var prior=analytic.hdrValue(x:0,y:row*16+8)
            for x in 1...512 {
                let v=analytic.hdrValue(x:x,y:row*16+8)
                try check(v.min()>=0 && v.max().isFinite,"invalid light sample")
                try check(distance(v,lut.hdrValue(x:x,y:row*16+8))<0.015*max(0.1,v.max()),"light LUT mismatch")
                try check(distance(v,prior)<0.05,"discontinuous highlight gradient")
                if row==3 { try check(v.max()-v.min()<0.003,"neutral highlight tint") }
                prior=v
            }
        }
        try check(distance(analytic.hdrValue(x:0,y:8),analytic.hdrValue(x:120,y:8))>0.003,
                  "out-of-gamut gradient flattened")
    }
}

func blueLights(_ engine:Renderer) throws {
    // A narrow-band emitter against a dim neutral background. The negative
    // camera-matrix lobes drive BT.2020 Y through zero partway up the ramp.
    let lights=try engine.target(width:512,height:128) { x,y in
        let t=Float(x)/511
        let emitter:RGB = y<64 ? [-0.04,-0.11,1] : [0.08,0.01,1]
        return RGB(repeating:0.08)+emitter*(20*t)
    }
    var r=Recipe()
    r.output.delivery = .appleHEIC
    for stock in ["","kodak_vision3_250d","fujifilm_provia_100f",Stock.silverPush.id] {
        r.film.enabled = !stock.isEmpty
        if r.film.enabled { r.film.stockID=stock }
        r.film.texture.enabled=false
        let f=try engine.develop(lights,recipe:r)
        for y in [32,96] {
            var previous=f.hdrValue(x:0,y:y)
            for x in 1..<512 {
                let c=f.hdrValue(x:x,y:y)
                try check(c.min()>=0 && c.max().isFinite && c.max()>0.01,"blue light blackout · "+stock)
                try check(distance(c,previous)<0.15,"blue light discontinuity · "+stock)
                previous=c
            }
            if stock.isEmpty || stock=="kodak_vision3_250d" {
                try check(previous.z>previous.y && previous.y>0.1*previous.z,"blue core chroma")
                try check(previous.y>f.hdrValue(x:128,y:y).y,"blue core inversion")
            }
        }
        if stock=="kodak_vision3_250d" {
            r.film.texture.enabled=true
            let textured=try engine.develop(lights,recipe:r)
            let image=try read(engine.encode(textured).data,512,128,options:r.output)
            let center=row(image,y:95)[448]
            try check(center.z>center.y && center.y>0.25,"blue light HEIC round trip")
        }
    }
}

func recoveredHighlights(_ engine:Renderer) throws {
    // A warm defocused light with an early red plateau, a green reversal
    // and a blue cast at the core. Units are relative to camera baseline.
    let ramp:[RGB]=[[0.4,0.29,0.08],[0.8,0.58,0.16],[1.13,0.84,0.23],
                    [1.16,0.99,0.30],[1.15,0.96,0.55],[1.14,1.00,0.77],
                    [1.12,1.06,0.97],[1.12,1.12,1.12],[1.18,1.17,1.27]]
    func scene(_ white:Float?) throws -> RawFrame {
        try engine.target(width:1025,height:97,recoveryWhite:white) { x,_ in
            if x<474 { return ramp[3]*2 } // Same color far from any core.
            if x<495 { return [0.45,0.32,0.2] }
            if x==496 { return [2.4,0.02,1.5] } // saturated magenta
            if x<500 { return [0.18,0.18,0.18] }
            return ramp[min((x-500)/2,ramp.count-1)]*2
        }
    }
    let light=try scene(2), uncalibrated=try scene(nil)
    var r=Recipe()
    r.develop.ev=1
    for pipeline in Pipeline.allCases {
        r.output.pipeline=pipeline
        let fixed=try engine.develop(light,recipe:r)
        let plain=try engine.develop(uncalibrated,recipe:r)
        r.develop.recoverHighlights=false
        let bypass=try engine.develop(light,recipe:r)
        r.develop.recoverHighlights=true
        for x in [40,490,496,498,506,522,1024] {
            try check(plain.hdrValue(x:x,y:48)==bypass.hdrValue(x:x,y:48),"recovery bypass")
            if x<500 {
                try check(fixed.hdrValue(x:x,y:48)==plain.hdrValue(x:x,y:48),"unrelated light or midtone changed")
            }
        }
        let values=ramp.indices.map { fixed.hdrValue(x:500+2*$0,y:48) }
        let luma=values.map { $0.x*0.229+$0.y*0.692+$0.z*0.079 }
        print("Recovered light",pipeline,luma)
        try check(zip(luma,luma.dropFirst()).allSatisfy(<),"clipped light luminance reversal")
        let center=values.last!
        try check(center.y>4 && center.max()-center.min()<0.005,"colored or clipped core")
        try check(values[2].x>values[2].y && values[2].y>values[2].z,"warm edge lost")
    }
    r.film.enabled=true
    let film=try engine.develop(light,recipe:r), reference=try engine.develop(uncalibrated,recipe:r)
    for x in 480...540 {
        try check(film.hdrValue(x:x,y:48)==reference.hdrValue(x:x,y:48),"extra highlight recovery on film")
    }
}

func displayContrast(_ engine:Renderer) throws {
    let samples:[Float]=[0,0.001,0.01,0.05,0.18,0.5,1,2,3,4,8,16,32,64]
    // Independent tabulation of the reference PQ OOTF anchored to 203 cd/m².
    let cd:[Float]=[0,0.0009933,0.25130,4.5352,25.6891,89.9241,203,449.773,711.754,983.514,2130.62,4584.78,9818.22,10000]
    let target=try engine.target(width:samples.count*64,height:64) { x,_ in RGB(repeating:samples[x/64]) }
    var r=Recipe()
    for mode in Pipeline.allCases {
        r.output.pipeline=mode
        let frame=try engine.develop(target,recipe:r)
        let values=samples.indices.map { frame.hdrValue(x:64*$0+32,y:32).y*203 }
        print("BT.2100",mode,"· nit",values)
        for i in samples.indices {
            try check(abs(values[i]-cd[i])<max(0.0001,cd[i]*0.002),"reference OOTF at \(samples[i])")
        }
        try check(zip(values,values.dropFirst()).allSatisfy(<),"reference OOTF is monotonic")
        var plus=r
        plus.develop.ev=1
        let stop=try engine.develop(target,recipe:plus)
        try check(stop.hdrValue(x:6*64,y:8)==frame.hdrValue(x:7*64,y:8),"EV must precede OOTF")
    }
}
/// Exercise the system drawing path, which may differ from direct GM interpolation.
func displayed(_ image:CGImage,at room:Float) throws -> Float {
    let bitmap=CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        | CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:32,
                            bytesPerRow:16*image.width,space:p3,bitmapInfo:bitmap),
          ctx.setEDRTargetHeadroom(room) else { throw DragonError("Test display context failed") }
    ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
    return ctx.data!.assumingMemoryBound(to:SIMD4<Float>.self)[64*image.width+704].y
}
func sharing(_ engine: Renderer) throws {
    let raw=try engine.target(width:1024,height:256) { x,y in
        let value=levels[x/128]
        return y<128 ? RGB(repeating:value) : RGB(0.8,0.42,0.25)*value
    }
    let variants:[(Delivery,Bool)]=[(.ultraJPEG,false)]+Delivery.allCases.map { ($0,true) }
    for (format,mono) in variants {
        var r=Recipe()
        r.output.delivery=format
        r.output.mono=mono
        let frame=try engine.develop(raw,recipe:r)
        let encoded=try engine.encode(frame)
        let path=out.appendingPathComponent((mono ? "Share":"ShareRGB")+format.suffix)
        try encoded.write(to:path,overwrite:true)
        let report=try engine.inspectHDR(path)
        try check(report.iso && report.mono==mono && report.peak>5.5,"inspect expanded HDR and channel count")
        let view=try encoded.displayImages()
        try check(view.hdr.containsImageSpecificToneMappingMetadata && view.hdr.shouldToneMap,"adaptive viewing metadata")
        try check(abs(view.hdr.contentHeadroom-1000/203)<0.003 && view.sdr.contentHeadroom<=1,"proof headroom")
        let diskSource=CGImageSourceCreateWithURL(path as CFURL,nil)!
        let disk=CGImageSourceCreateImageAtIndex(diskSource,0,
                             [kCGImageSourceDecodeRequest:kCGImageSourceDecodeToHDR,
                              kCGImageSourceShouldAllowFloat:true] as CFDictionary)!
        var displayedValues=[Float]()
        for room:Float in [1,1.2,2,3,1000/203,8] {
            let a=try displayed(view.hdr,at:room), b=try displayed(disk,at:room)
            try check(abs(a-b)<0.003,"displayed file diverged from proof")
            displayedValues.append(a)
        }
        print("System drawing · preview and file",displayedValues)
        try check(displayedValues[2]<displayedValues[4] && abs(displayedValues[4]-2.22)<0.07,"system display adaptation")
        var matched=r
        matched.output.white=203
        let aligned=try engine.develop(raw,recipe:matched)
        try check(aligned.hdrValue(x:704,y:64)==frame.hdrValue(x:704,y:64),"SDR white altered HDR white")
        try check(aligned.baseValue(x:704,y:64).y<frame.baseValue(x:704,y:64).y,"203 SDR comparison")
        let base=CIImage(data:encoded.data,options:[.expandToHDR:false,.toneMapHDRtoSDR:false])!
        let gain=CIImage(data:encoded.data,options:[.auxiliaryHDRGainMap:true])!
        let sdr=row(CIImage(cgImage:view.sdr),y:191)
        var samples=[Float]()
        for headroom:Float in [1,1.2,2,3,1000/203,8] {
            let img=base.applyingGainMap(gain,headroom:headroom)
            let v=row(img,y:191)[704].y
            samples.append(v)
        }
        print("Display · gain-map patch at 1, 1.2, 2, 3, 4.93, 8×",samples)
        try check(abs(samples[0]-sdr[704].y)<0.01 && abs(samples[4]-samples[5])<0.001,"base and maximum endpoints")
        try check(zip(samples.prefix(4),samples.dropFirst()).allSatisfy(<),"display headroom interpolation")
        // Interpolate in log gain from the selected SDR base to the HDR master.
        let weight=log2f(2)/log2f(encoded.fileHeadroom)
        let expected=sdr[704].y*powf(frame.hdrValue(x:704,y:64).y/sdr[704].y,weight)
        try check(abs(samples[2]-expected)<0.06 && abs(samples[4]-2.22)<0.07,"gain map adaptation")
        if format == .ultraJPEG && mono {
            guard let end=encoded.data.range(of:Data([0xff,0xd9,0xff,0xd8])) else { throw DragonError("Missing map") }
            let stripped=out.appendingPathComponent("SDR-only.jpg")
            // Simulate a service that re-encodes the primary image without auxiliary data.
            let sdr=CIImage(data:encoded.data.prefix(end.lowerBound+2),options:[.expandToHDR:false,.toneMapHDRtoSDR:false])!
            try context.writeJPEGRepresentation(of:sdr,to:stripped,colorSpace:CGColorSpace(name:CGColorSpace.displayP3)!)
            let sdrReport=try engine.inspectHDR(stripped)
            print("Inspector · HDR and SDR peaks",report.peak,sdrReport.peak)
            try check(!sdrReport.iso && !sdrReport.legacy && sdrReport.peak<=1.001,"detect SDR-only file")
        }
        let image=try read(encoded.data,1024,256,options:frame.output)
        let gray=row(image,y:191), color=row(image,y:63)
        var worst:Float=0
        for i in 0..<8 {
            let x=64+128*i
            for (a,b) in [(gray[x],frame.hdrValue(x:x,y:64)),(color[x],frame.hdrValue(x:x,y:192))] {
                worst=max(worst,distance(a,b)/max(0.1,b.x))
            }
        }
        print(format,mono ? "· mono":"· RGB",encoded.mapWidth,encoded.mapHeight,"headroom",image.contentHeadroom,"error",worst)
        try check(worst<0.075,"compatibility round trip")
    }
}
func silverPush(_ engine:Renderer) throws {
    let target=try engine.target(width:1024,height:128) { x,y in
        if y<64 { return RGB(repeating:0.184*exp2f(Float(x/128-2))) }
        let colors:[RGB]=[[1,0,0],[0,1,0],[0,0,1],[0.18,0.18,0.18]]
        return colors[x/256]
    }
    var r=Recipe()
    r.film.enabled=true
    r.film.texture.halation=false
    r.film.texture.grain=false
    let vision=try engine.develop(target,recipe:r)
    r.film.stockID=Stock.silverPush.id
    let clean=try engine.develop(target,recipe:r)
    func steps(_ f:Frame) -> [Float] { (0..<8).map { f.hdrValue(x:$0*128+64,y:32).y } }
    let values=steps(clean), reference=steps(vision)
    try check(values[1]<reference[1] && values[3]>reference[3],"silver contrast")
    try check(values[5]>1 && zip(values,values.dropFirst()).allSatisfy(<),"silver highlight separation")
    for pipeline in Pipeline.allCases {
        r.output.pipeline=pipeline
        r.film.texture=FilmTexture()
        let frame=try engine.develop(target,recipe:r)
        r.film.neutralBalance.toggle()
        let repeatFrame=try engine.develop(target,recipe:r)
        for x in 0..<1024 {
            let color=frame.hdrValue(x:x,y:96)
            try check(color.max()-color.min()<0.0001,"silver grain is not neutral")
            try check(color==repeatFrame.hdrValue(x:x,y:96),"silver grain repeatability")
        }
        for delivery in Delivery.allCases {
            r.output.delivery=delivery
            r.output.mono=true
            r.output.longEdge=768
            let encoded=try engine.encode(engine.develop(target,recipe:r))
            let decoded=try row(read(encoded.data,768,96,options:r.output.resolved),y:73)
            for x in stride(from:48,to:768,by:96) {
                let v=decoded[x]
                try check(v.max()-v.min()<0.015*max(0.1,v.y),"encoded silver tint")
            }
            try check(decoded[720].y>1,"silver HDR output")
        }
        r.output.longEdge=nil
    }
    print("Silver Push · clean ramp",values)
}

func filmMTF(_ engine:Renderer) throws {
    // 192 pixels / mm. Project onto the input sinusoid after development,
    // comparing identical exposures with and without the final filter.
    let bands=[(12,0),(20,0),(40,0),(80,0),(30,40)]
    func wave(_ x:Int,_ y:Int) -> Float {
        let (u,v)=bands[y/64]
        return cosf(2 * Float.pi * Float((x*u+y*v)%192)/192)
    }
    let chart=try engine.target(width:3072,height:64*bands.count) { x,y in
        RGB(repeating:0.184*(1+0.07*wave(x,y)))
    }
    func amplitude(_ f:Frame,_ i:Int) -> Float {
        let y=i*64+32
        var sum:Float=0
        for x in 192..<576 { sum+=wave(x,y)*f.hdrValue(x:x,y:y).y }
        return sum
    }
    var r=Recipe()
    try check(r.film.texture.mtf,"MTF enabled by default")
    r.film.texture.halation=false
    r.film.texture.grain=false
    r.film.texture.formatMM=16
    let raw=try engine.develop(chart,recipe:r)
    r.film.texture.mtf=false
    let bypass=try engine.develop(chart,recipe:r)
    for x in 0..<192 {
        try check(raw.hdrValue(x:x,y:224)==bypass.hdrValue(x:x,y:224),"MTF on non-film path")
    }
    r.film.enabled=true
    for stock in Stock.catalog {
        r.film.stockID=stock.id
        r.film.texture.mtf=false
        let clean=try engine.develop(chart,recipe:r)
        r.film.texture.mtf=true
        let filtered=try engine.develop(chart,recipe:r)
        let gain=bands.indices.map { amplitude(filtered,$0)/amplitude(clean,$0) }
        print("MTF",stock.name,gain)
        try check(gain.allSatisfy { $0.isFinite && $0>0 && $0<1.3 } &&
                  gain[3]<0.50 && gain[2]>gain[3],"MTF rolloff · "+stock.name)
        if stock.id=="kodak_vision3_250d" {
            try check(abs(gain[1]-0.91)<0.025 && abs(gain[2]-0.58)<0.025 &&
                      abs(gain[3]-0.32)<0.025 && abs(gain[4]-0.47)<0.07,"250D chart")
            try check((192..<384).contains { x in
                filtered.baseValue(x:x,y:224) != clean.baseValue(x:x,y:224)
            },"SDR base must use filtered pixels")
            r.film.texture.formatMM=32
            let larger=try engine.develop(chart,recipe:r)
            let ratio=amplitude(larger,3)/amplitude(clean,3)
            try check(abs(ratio-gain[2])<0.025,"cycles per mm must scale with the format")
            r.film.texture.formatMM=16
        }
        if stock.id=="kodak_portra_400" {
            try check(abs(gain[0]-1.13)<0.025 && abs(gain[3]-0.35)<0.025,"Portra mid-band boost")
        }
    }
    // DC, HDR clipping and ringing at a bright edge, including an image
    // narrower than the filter support and a 90-degree orientation change.
    let edge=try engine.target(width:1,height:3072) { _,y in
        // A dark speck within the filter radius makes a simple min/max
        // clamp insufficient to prevent a black band beside the light.
        RGB(repeating:y==1518 ? 0 : (y<1536 ? 0.018:3))
    }
    r.film.stockID="kodak_portra_400"
    let frame=try engine.develop(edge,recipe:r)
    r.film.texture.halation=true
    r.film.texture.halationStrength=0
    r.film.texture.scatter=1
    let withoutReflection=try engine.develop(edge,recipe:r)
    r.film.texture.halation=false
    r.film.texture.mtf=false
    let original=try engine.develop(edge,recipe:r)
    let low=original.hdrValue(x:0,y:1), high=original.hdrValue(x:0,y:3000)
    try check(high.y>1 && frame.hdrValue(x:0,y:1)==low && frame.hdrValue(x:0,y:3000)==high,"MTF DC or HDR headroom")
    try check(frame.hdrValue(x:0,y:1535).y>low.y,"vertical MTF")
    for y in 1524..<1580 {
        let v=frame.hdrValue(x:0,y:y)
        try check(v==withoutReflection.hdrValue(x:0,y:y),"MTF and scatter must not stack")
        try check(v.y>=0.95*low.y && v.y<=high.y*1.001 && v.min()>=0,"MTF edge ringing")
    }
}

func linkedFormat(_ engine:Renderer,_ id:String,mtf:Bool) throws {
    // Identical framing at three physical film sizes. Measure the extent of
    // back reflection and grain autocorrelation separately on the dark side.
    let strip=try engine.target(width:4096,height:64) { x,_ in RGB(repeating:x<2048 ? 0.18:3) }
    var r=Recipe()
    r.film.enabled=true
    r.film.stockID=id
    r.film.texture.mtf=mtf
    r.output.longEdge=nil // Measure grain and reflection at native resolution.
    var previous=(radius:Float.infinity,correlation:Float.infinity,rms:Float.infinity)
    for mm:Float in [16,35,70] {
        r.film.texture.formatMM=mm
        r.film.texture.halation=false
        r.film.texture.grain=false
        // Subtract the matching MTF-only edge to isolate reflected light.
        let clean=try engine.develop(strip,recipe:r)
        let mid=clean.hdrValue(x:0,y:0).x
        r.film.texture.halation=true
        r.film.texture.scatter=0
        let halo=try engine.develop(strip,recipe:r)
        var mass:Float=0, moment:Float=0
        for x in 0..<192 {
            let difference=max(0,halo.hdrValue(x:2047-x,y:32).x-clean.hdrValue(x:2047-x,y:32).x)
            moment+=difference*(Float(x)+0.5)
            mass+=difference
        }
        r.film.texture.halation=false
        r.film.texture.grain=true
        let grain=try engine.develop(strip,recipe:r)
        var sum:Double=0, squares:Double=0, pairs:Double=0
        for y in 0..<64 {
            for x in 0..<1024 {
                let value=Double(grain.hdrValue(x:x,y:y).x-mid)
                sum+=value
                squares+=value*value
                pairs+=value*Double(grain.hdrValue(x:x+1,y:y).x-mid)
            }
        }
        let bias=sum*sum/65536
        let radius=moment/mass, correlation=Float((pairs-bias)/(squares-bias))
        let rms=Float(sqrt((squares-bias)/65536))
        print(id,mm,"mm · radius",radius,"· grain correlation",correlation,"· RMS",rms,"· relative shift",sum/65536/Double(mid))
        try check(radius>0 && radius<previous.radius*0.75,"halation must scale with format")
        try check(correlation<previous.correlation-0.05 && rms<previous.rms,"grain must scale with format")
        previous=(radius,correlation,rms)
    }
}

func texture(_ engine:Renderer) throws {
    let w=1024, h=192
    let strip=try engine.target(width:w,height:h) { x,_ in
        RGB(repeating:(500...524).contains(x) ? 8:0.12)
    }
    var recipe=Recipe()
    recipe.film.enabled=true
    // Isolate the legacy scatter model, which MTF replaces when enabled.
    recipe.film.texture.mtf=false
    recipe.film.texture.formatMM=8
    recipe.film.texture.grain=false
    recipe.film.texture.halation=false
    let clean=try engine.develop(strip,recipe:recipe)
    var preset=recipe
    preset.film.texture=FilmTexture()
    preset.film.texture.enabled=false
    let bypass=try engine.develop(strip,recipe:preset)
    for x in 0..<w {
        try check(clean.hdrValue(x:x,y:80)==bypass.hdrValue(x:x,y:80),"master texture bypass")
    }
    preset.film.texture.enabled=true
    for format in FilmFormat.allCases {
        preset.film.texture.formatMM=format.rawValue
        let image=try engine.develop(strip,recipe:preset)
        let sample=image.hdrValue(x:525,y:80)
        try check(sample.x.isFinite && sample.y.isFinite && sample.z.isFinite,"film aperture")
    }
    recipe.film.texture.halation=true
    recipe.film.texture.scatter=0
    let halo=try engine.develop(strip,recipe:recipe)
    let far=halo.hdrValue(x:80,y:80)
    let delta=halo.hdrValue(x:530,y:80)-clean.hdrValue(x:530,y:80)
    print("Reflection near bright strip",delta,"· far",far)
    try check(distance(far,clean.hdrValue(x:80,y:80))<0.0015,"uniform halation normalization")
    try check(delta.x>0.002 && delta.x>delta.y && delta.x>delta.z,"red-biased back reflection")
    recipe.film.texture.halationScale=2
    let wide=try engine.develop(strip,recipe:recipe)
    try check(wide.hdrValue(x:544,y:80).x>halo.hdrValue(x:544,y:80).x,"halation radius")
    recipe.film.texture.halationStrength=0
    recipe.film.texture.scatter=1
    let scattered=try engine.develop(strip,recipe:recipe)
    try check(scattered.hdrValue(x:525,y:80).y>clean.hdrValue(x:525,y:80).y,"in-emulsion scatter")
    recipe.film.texture.halation=false
    recipe.film.texture.grain=true
    let grain=try engine.develop(strip,recipe:recipe)
    recipe.develop.useOOTF=false
    let second=try engine.develop(strip,recipe:recipe)
    recipe.film.texture.grainStrength=0
    let off=try engine.develop(strip,recipe:recipe)
    recipe.film.texture.grainStrength=1
    recipe.film.texture.grainArea=0.6
    let coarse=try engine.develop(strip,recipe:recipe)
    var sq:Float=0, large:Float=0, mean:Float=0
    for y in 0..<128 {
        for x in 0..<256 {
            let g=grain.hdrValue(x:x,y:y)
            let reference=clean.hdrValue(x:x,y:y)
            try check(g==second.hdrValue(x:x,y:y),"repeatable grain, skip RAW OOTF on film")
            try check(reference==off.hdrValue(x:x,y:y),"zero texture bypass")
            let d=g.y-reference.y
            let big=coarse.hdrValue(x:x,y:y).y-reference.y
            mean+=d; sq+=d*d; large+=big*big
        }
    }
    print("CMY grain · mean shift",mean/32768,"· RMS",sqrtf(sq/32768),"· larger grains",sqrtf(large/32768))
    try check(sq>0.002 && large>1.3*sq && abs(mean/32768)<0.005,"grain variance and bias")
    recipe.film.texture=FilmTexture()
    recipe.film.stockID="fujifilm_provia_100f"
    let reversal=try engine.develop(strip,recipe:recipe)
    recipe.film.fullACES=false
    recipe.develop.useOOTF=true
    let same=try engine.develop(strip,recipe:recipe)
    for x in 0..<w {
        try check(reversal.hdrValue(x:x,y:7)==same.hdrValue(x:x,y:7),"reversal bypass with spatial passes")
    }
    let edge=try engine.target(width:7,height:1) { _,_ in RGB(repeating:0.18) }
    let narrow=try engine.develop(edge,recipe:recipe)
    try check(narrow.hdrValue(x:1,y:0).x.isFinite,"narrow film target")
}
func resizing(_ engine:Renderer) throws {
    var r=Recipe()
    try check(r.output.longEdge==3072 && r.output.tone == .rcm && r.output.parallel==4,"export defaults")
    try check(r.output.dimensions(width:6000,height:4000)==(3072,2048) &&
              r.output.dimensions(width:4000,height:6000)==(2048,3072) &&
              r.output.dimensions(width:1600,height:900)==(1600,900),"3K default sizing")
    r.develop.useOOTF=false
    r.output.tone = .reinhard // The analytic resize reference below uses Reinhard.
    r.output.longEdge=0
    try check((try? r.output.validate()) == nil,"zero long edge")
    for (w,h,edge,ew,eh) in [(601,400,301,301,200),(400,601,301,200,301),
                             (502,502,231,231,231),(343,211,900,343,211),
                             (501,303,1,1,1),(384,160,96,96,40)] {
        try autoreleasepool {
            r.output.longEdge=edge
            r.output.mapScale=3
            r.output.pipeline = w>h ? .lut:.parametric
            let pixels=try engine.target(width:w,height:h) { x,y in
                if edge==1 { return RGB(repeating:3) }
                if y < h/2 { return RGB(repeating:x<w/2 ? 0.2:1.5) }
                return RGB(repeating:(x+y)%2==0 ? 0.0:6.0)
            }
            let frame=try engine.develop(pixels,recipe:r)
            print("Resize",w,h,"→",frame.width,frame.height,"· edge",edge)
            try check(frame.width==ew && frame.height==eh,"aspect ratio or no-upscale")
            if edge==1 {
                try check(abs(frame.hdrValue(x:0,y:0).x-3)<0.05,"tiny image")
            } else {
                let left=frame.hdrValue(x:ew/4,y:eh/4).x
                let right=frame.hdrValue(x:3*ew/4,y:eh/4).x
                try check(abs(left-0.2)<0.005 && abs(right-1.5)<0.01,"orientation or HDR clipping")
                if edge<max(w,h) {
                    let high=frame.hdrValue(x:ew/2,y:3*eh/4).x
                    try check(abs(high-3)<0.05,"resize in linear light")
                    let sdr=frame.baseValue(x:ew/2,y:3*eh/4).x
                    let expected=powf(609/(609+120),1/2.2)
                    try check(abs(sdr-expected)<0.01,"resize before SDR mapping")
                }
            }
            let jpeg=try engine.encode(frame)
            let image=try read(jpeg.data,ew,eh,options:r.output)
            if edge<max(w,h) && edge>1 {
                let y=eh*3/4
                let rebuilt=row(image,y:eh-y-1)[ew/2]
                try check(abs(rebuilt.x-3)<0.22,"resized gain alignment")
            }
        }
    }
}

func cameraFormats() throws {
    try check(CameraRAW.importTypes.contains { $0.identifier=="com.fuji.raw-image" },"RAF picker")
    try check(CameraRAW.preferredIdentifier(["public.jpeg","public.camera-raw-image","com.fuji.raw-image"])
              == "com.fuji.raw-image","prefer RAF in a paired asset")
    try check(CameraRAW.preferredIdentifier(["public.jpeg","public.heic"]) == nil,"rendered Photos asset")
    for ext in ["DNG","cr2","Cr3","CRW","ARW","SR2","SRF","NEF","nrw","RAF","raf","RaF","ORF","RW2"] {
        try check(CameraRAW.accepts(out.appendingPathComponent("image."+ext)),"RAW type "+ext)
    }
    for name in ["image.jpg","image.heic","image.tiff","image.png","image.NEF.txt","image","image.unknown"] {
        try check(!CameraRAW.accepts(out.appendingPathComponent(name)),"non-RAW type "+name)
    }
    try check(!CameraRAW.accepts(out.appendingPathComponent("folder.ARW",isDirectory:true)),"RAW directory")
    try check(!CameraRAW.accepts(URL(string:"https://example.org/file.CR3")!),"remote URL")

    let fake=out.appendingPathComponent(UUID().uuidString+".NEF")
    defer { try? FileManager.default.removeItem(at:fake) }
    try context.writePNGRepresentation(of:CIImage.white.cropped(to:CGRect(x:0,y:0,width:8,height:8)),
        to:fake,format:.RGBA8,colorSpace:CGColorSpace(name:CGColorSpace.sRGB)!)
    let info=try? Renderer.inspect(fake)
    try check(info == nil,"renamed PNG accepted as RAW")
    let raf=fake.deletingPathExtension().appendingPathExtension("RaF")
    defer { try? FileManager.default.removeItem(at:raf) }
    try FileManager.default.copyItem(at:fake,to:raf)
    try check(CameraRAW.source(for:raf) == nil,"renamed PNG accepted as RAF")
    try Data("FUJIFILMCCD-RAW ".utf8).write(to:raf)
    try check((try? Renderer.inspect(raf)) == nil,"truncated RAF accepted")
}

func camera(_ engine:Renderer,_ url:URL,into directory:URL) throws {
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let info=try Renderer.inspect(url)
    try check(!info.camera.isEmpty && info.camera==info.camera.trimmingCharacters(in:.whitespacesAndNewlines),"camera name")
    print("Camera RAW",info)
    var r=Recipe()
    try autoreleasepool {
        let pixels=try engine.decode(url,develop:r.develop,maxEdge:1024)
        let first=try engine.develop(pixels,recipe:r)
        try check(r.develop.matchPreview,"default preview match")
        try check(pixels.camera?.baseline==info.baseline,"camera baseline changed during metering")
        // The automatic correction must be exactly one ordinary scene EV adjustment.
        var manual=r
        manual.develop.matchPreview=false
        let correction=pixels.camera?.previewEV ?? 0
        print("Preview match EV",pixels.camera?.previewEV as Any)
        try check((-2...2).contains(correction),"preview EV range")
        manual.develop.ev=correction
        let same=try engine.develop(pixels,recipe:manual)
        for y in stride(from:0,to:first.height,by:32) {
            for x in stride(from:0,to:first.width,by:32) {
                try check(first.hdrValue(x:x,y:y)==same.hdrValue(x:x,y:y),"preview EV applied twice")
            }
        }
        var warm=r
        warm.develop.temperature=info.temperature<5500 ? 7200:3700
        warm.develop.tint=info.tint+12
        let warmRaw=try engine.decode(url,develop:warm.develop,maxEdge:1024)
        try check(warmRaw.camera?.previewEV==pixels.camera?.previewEV,"white balance changed exposure")
        let second=try engine.develop(warmRaw,recipe:warm)
        var delta:Float=0
        for y in stride(from:0,to:first.height,by:32) {
            for x in stride(from:0,to:first.width,by:32) {
                delta=max(delta,distance(first.hdrValue(x:x,y:y),second.hdrValue(x:x,y:y)))
            }
        }
        print("White balance · max sampled change",delta)
        if first.statistics().peak>0.01 { try check(delta>0.0001,"white balance had no effect") }
    }
    for name in ["Linear","BT2100","Vision3","Provia","Vision3-2048","Mono-2048","Apple-JPEG","Apple-HEIC"] {
        try autoreleasepool {
            let start=ProcessInfo.processInfo.systemUptime
            r.output.delivery=name=="Apple-HEIC" ? .appleHEIC : (name=="Apple-JPEG" ? .appleJPEG:.ultraJPEG)
            r.output.mono=name=="Mono-2048" || r.output.delivery != .ultraJPEG
            r.output.longEdge=name=="Vision3-2048" || r.output.mono ? 2048:nil
            r.develop.useOOTF=name != "Linear"
            r.film.enabled=name.hasPrefix("Vision3") || name=="Provia"
            r.film.stockID=name=="Provia" ? "fujifilm_provia_100f":"kodak_vision3_250d"
            let frame=try engine.render(url,recipe:r)
            let expected=r.output.dimensions(width:info.width,height:info.height)
            try check(expected==(frame.width,frame.height),"camera output size")
            let encoded=try engine.encode(frame)
            let file=directory.appendingPathComponent(name+r.output.delivery.suffix)
            try encoded.write(to:file,overwrite:true)
            let t=ProcessInfo.processInfo.systemUptime-start
            let image=try read(encoded.data,frame.width,frame.height,options:r.output)
            let y=frame.height/2,decoded=row(image,y:frame.height-y-1)
            var sum:Double=0,signal:Double=0
            for x in 0..<frame.width {
                let original=frame.hdrValue(x:x,y:y)
                sum+=Double(distance(decoded[x],original))
                signal+=Double(max(original.x,original.y,original.z))
            }
            let ratio=sum/max(signal,0.000001)
            print(name,frame.width,frame.height,"· peak",frame.statistics().peak,"· encode",t,"s · center row error",ratio)
            if r.output.mono {
                let report=try engine.inspectHDR(file)
                print("Shared sample",name,"· mono",report.mono,"· headroom",report.headroom,"· decoded peak",report.peak)
                try check(report.mono && report.iso,"missing single-channel gain map")
            }
            try check(ratio<0.20,"camera HDR registration or color")
        }
    }
}

do {
    try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
    try math()
    try exportNames()
    try cameraFormats()
    let engine=try Renderer()
    print(engine.deviceName)
    try filmMTF(engine)
    try displayContrast(engine)
    try highlightColor(engine)
    try blueLights(engine)
    try recoveredHighlights(engine)
    try sharing(engine)
    try filmBalance(engine)
    for enabled in [false,true] {
        try linkedFormat(engine,"kodak_vision3_250d",mtf:enabled)
        try linkedFormat(engine,Stock.silverPush.id,mtf:enabled)
    }
    try silverPush(engine)
    try texture(engine)
    try tonalControls(engine)
    try synthetic(engine)
    try resizing(engine)
    let inputs=CommandLine.arguments.dropFirst()
    for (index,path) in inputs.enumerated() {
        let url=URL(fileURLWithPath:path)
        let directory=inputs.count==1 ? out:out.appendingPathComponent("\(index+1)-"+url.lastPathComponent)
        try autoreleasepool { try camera(engine,url,into:directory) }
    }
    print("PASS")
} catch { print(error.localizedDescription); exit(1) }

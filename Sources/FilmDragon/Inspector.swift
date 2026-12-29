import AppKit
#if SWIFT_PACKAGE
import FilmCore
#endif

final class Inspector: Surface {
    static let width:CGFloat=314
    private static let margin:CGFloat=14
    private let inset=Inspector.margin
    private var span:CGFloat { sheet.frame.width-2*inset }
    private let headerHeight:CGFloat=100
    lazy var modes=NSSegmentedControl(labels:["Basic","Pro"],trackingMode:.selectOne,
                                               target:self,action:#selector(changeInspectorMode))
    var pro:Bool { modes.selectedSegment==1 }
    var modeChanged:()->Void = {}
    private var bodySize:CGFloat { pro ? 11.5:12.5 }
    private var row:CGFloat { pro ? 26:30 }
    private let viewport=NSScrollView()
    private let sheet=Surface(color:Palette.panel)
    private let sizing=SizeOptions(width:Inspector.width-2*Inspector.margin)
    private let scope=Scope()
    private let light=label("",10.5,Palette.dim,.medium,mono:true,align:.right)
    private var y:CGFloat=0
    private var jpegQuality=Output().quality
    private var heicQuality=Output().quality
    private(set) var proofAtExportSize=true
    var proofChanged:()->Void = {}
    var showNotes:()->Void = {}
    private var camera:CameraInfo?
    private var recipe=Recipe()
    var changed: (Recipe)->Void = { _ in }

    init() {
        super.init(color:Palette.panel)
        sheet.frame.size.width=Self.width
        sheet.autoresizingMask = .width
        // The readout and graph live above the scroll view. Rebuilding a
        // control or scrolling to the end never moves the histogram.
        put(label(L("Histogram"),11.5,Palette.text,.semibold),inset,7,78,17)
        put(light,inset+78,8,span-78,17)
        put(scope,inset,28,span,64)
        modes.selectedSegment=0
        modes.segmentStyle = .rounded
        modes.controlSize = .small
        modes.font = .systemFont(ofSize:11.5,weight:.medium)
        modes.selectedSegmentBezelColor=Palette.active
        modes.setAccessibilityLabel(L("Inspector mode"))
        for i in 0...1 { modes.setWidth(54,forSegment:i) }
        put(Surface(color:Palette.line),0,headerHeight-1,Self.width,1)
        viewport.drawsBackground=false
        viewport.hasVerticalScroller=true
        viewport.autohidesScrollers=true
        viewport.scrollerStyle = .overlay
        viewport.horizontalScrollElasticity = .none
        viewport.frame=NSRect(x:0,y:headerHeight,width:Self.width,height:1)
        viewport.documentView=sheet
        addSubview(viewport)
        sizing.onChange={ [weak self] edge,resize in
            self?.recipe.output.longEdge=edge
            self?.update(resize)
        }
        display(recipe,nil)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        viewport.frame=NSRect(x:0,y:headerHeight,width:bounds.width,height:max(0,bounds.height-headerHeight))
    }

    @objc private func changeInspectorMode() {
        window?.makeFirstResponder(nil)
        // Never leave a hidden overwrite option armed.
        if !pro && recipe.output.overwrite {
            recipe.output.overwrite=false
            changed(recipe)
        }
        viewport.contentView.scroll(to:.zero)
        rebuild()
        modeChanged()
    }

    func display(_ r:Recipe,_ info:CameraInfo?) {
        camera=info
        recipe=r
        scope.histogram=[]
        light.stringValue=L("Linear light  ·  1× = 203 nit")
        scope.setAccessibilityValue(light.stringValue)
        rebuild()
    }
    func stats(_ summary: (histogram:[Int],peak:Float,extended:Float)) {
        scope.histogram=summary.histogram
        light.stringValue=fmt("Peak %.2f×  ·  %.1f%% above white",summary.peak,summary.extended*100)
        scope.setAccessibilityValue(light.stringValue)
    }
    private func update(_ build:Bool=false) {
        changed(recipe)
        if build { rebuild() }
    }
    private func divider(_ gap:CGFloat=6) {
        y+=gap
        sheet.put(Surface(color:Palette.line),inset,y,span,1).autoresizingMask = .width
        y+=gap+1
    }
    @discardableResult private func section(_ number:String,_ title:String) -> CGFloat {
        if y>0 {
            y+=6
            sheet.put(Surface(color:Palette.line),0,y,sheet.frame.width,1).autoresizingMask = .width
            y+=1
        }
        let top=y
        sheet.put(label(number,10.5,Palette.accent,.semibold,mono:true),inset,y+9,21,16)
        sheet.put(label(title,bodySize+1,Palette.text,.semibold),inset+22,y+7,134,20)
        y+=pro ? 32:35
        return top
    }
    private func actionButton(_ title:String,_ icon:String,at top:CGFloat,
                              _ action:@escaping (Inspector)->Void) {
        let button=Button("",icon,.plain) { [weak self] in if let self { action(self) } }
        button.setAccessibilityLabel(title)
        button.toolTip=title
        sheet.put(button,inset+span-25,top+3,25,24).autoresizingMask = .minXMargin
    }
    private func hint(_ text:String) {
        let field=NSTextField(wrappingLabelWithString:text)
        field.font = .systemFont(ofSize:10.5)
        field.textColor=Palette.dim
        let height=ceil(field.cell?.cellSize(forBounds:NSRect(x:0,y:0,width:span,height:400)).height ?? 16)+2
        sheet.put(field,inset,y,span,height).autoresizingMask = .width
        y+=height+3
    }
    private func toggle(_ name:String,_ value:Bool,enabled:Bool=true,detail:String?=nil,readout:String?=nil,
                        tip:String?=nil,_ action:@escaping(Inspector,Bool)->Void) {
        let title=sheet.put(label(name,bodySize,enabled ? Palette.text:Palette.quiet),inset,y+3,span-(readout == nil ? 35:130),19)
        title.autoresizingMask = .width
        if let detail {
            // Keep the Basic texture heading prominent even when its switch is disabled.
            title.textColor = .white
            title.font = .systemFont(ofSize:bodySize,weight:.semibold)
            title.frame.size.width=ceil(title.intrinsicContentSize.width)+6
            let x=title.frame.width+4
            title.autoresizingMask = .maxXMargin
            let note=label(detail,11,Palette.dim)
            if !enabled { note.alphaValue=0.67 }
            sheet.put(note,inset+x,y+5,span-x-48,17).autoresizingMask = .width
        }
        if let readout {
            let field=label(readout,11,Palette.dim,.medium,mono:true,align:.right)
            sheet.put(field,inset+span-127,y+3,84,19).autoresizingMask = .minXMargin
        }
        let control=Switch(value) { [weak self] on in if let self { action(self,on) } }
        control.setAccessibilityLabel(name)
        if let detail { control.setAccessibilityHelp(detail) }
        control.isEnabled=enabled
        control.controlSize=pro ? .mini:.small
        title.toolTip=tip
        control.toolTip=tip
        sheet.put(control,inset+span-35,y,34,22).autoresizingMask = .minXMargin
        y+=pro ? 23:28
    }
    private func menu(_ name:String,_ titles:[String],_ selected:Int,separators:IndexSet=[],enabled:Bool=true,tip:String?=nil,
                      _ action:@escaping(Inspector,Int)->Void) {
        let width:CGFloat = name.isEmpty ? 0:104
        if width>0 { sheet.put(label(name,bodySize),inset,y+5,width-2,18).toolTip=tip }
        let popup=Popup(titles,selected:selected,separators:separators) { [weak self] i in if let self { action(self,i) } }
        popup.isEnabled=enabled
        popup.font = .systemFont(ofSize:bodySize)
        popup.setAccessibilityLabel(name.isEmpty ? L("Film stock"):name)
        popup.toolTip=tip
        sheet.put(popup,inset+width-3,y,span-width+6,pro ? 24:27).autoresizingMask = .width
        y+=row+1
    }
    private func num(_ name:String,_ value:Float,_ range:ClosedRange<Float>,_ digits:Int=0,_ by:Float=1,
                     unit:String="",log:Bool=false,open:Bool=false,axis:Numeric.Axis = .normal,
                     enabled:Bool=true,tip:String?=nil,reset:(title:String,value:Float)?=nil,_ action:@escaping(Inspector,Float)->Void) {
        let width=span-(reset == nil ? 0:32)
        let n=Numeric(width:width,name:name,value:value,range:range,digits:digits,step:by,log:log,openRange:open,
                      unit:unit,axis:axis,large:!pro) { [weak self] v in
            guard let self else { return }
            action(self,v)
            self.update()
        }
        n.toolTip=tip
        n.isEnabled=enabled
        sheet.put(n,inset,y,width,23).autoresizingMask = .width
        if let reset {
            actionButton(reset.title,"arrow.counterclockwise",at:y-3) {
                action($0,reset.value)
                $0.update(true)
            }
        }
        y+=row
    }

    private func rawControls() {
        let top=section("01",L("RAW adjustments"))
        actionButton(L("Reset"),"arrow.counterclockwise",at:top) {
            $0.recipe.develop=Develop()
            $0.update(true)
        }
        if camera != nil {
            let asShot=Button(L("As shot"),"eyedropper.halffull",.plain) { [weak self] in
                self?.recipe.develop.temperature=nil
                self?.recipe.develop.tint=nil
                self?.update(true)
            }
            asShot.font = .systemFont(ofSize:10.5,weight:.medium)
            sheet.put(asShot,inset+span-124,top+3,95,24).autoresizingMask = .minXMargin
        }
        let d=recipe.develop
        num(L("Exposure"),d.ev,-6...6,2,0.05,unit:"EV") { $0.recipe.develop.ev=$1 }
        num(L("Temperature"),d.temperature ?? camera?.temperature ?? 5500,2000...50000,0,10,
            unit:"K",log:true,axis:.temperature) { $0.recipe.develop.temperature=$1 }
        num(L("Tint"),d.tint ?? camera?.tint ?? 0,-150...150,1,0.5,axis:.tint) { $0.recipe.develop.tint=$1 }
        num(L("Highlights"),d.highlightEV,Develop.toneRange,2,0.05,unit:"EV") { $0.recipe.develop.highlightEV=$1 }
        num(L("Middle gray"),d.midGrayEV,Develop.toneRange,2,0.05,unit:"EV") { $0.recipe.develop.midGrayEV=$1 }
        num(L("Shadows"),d.shadowEV,Develop.toneRange,2,0.05,unit:"EV") { $0.recipe.develop.shadowEV=$1 }
        if pro, let versions=camera?.decoders {
            let choices=versions.supported
            let index=d.decoderVersion.flatMap { choices.firstIndex(of:$0) }
            menu(L("RAW decoder"),[fmt("Auto · %@",versions.automatic)]+choices,
                 index.map { $0+1 } ?? 0,enabled:!choices.isEmpty) { inspector,i in
                inspector.recipe.develop.decoderVersion=i==0 ? nil:choices[i-1]
                inspector.update()
            }
        }
        if let camera { lensControls(camera,d) }
        guard pro else { return }
        if let camera {
            toggle(L("Camera baseline"),d.useBaseline,readout:String(format:"%+.2f EV",camera.baseline)) {
                $0.recipe.develop.useBaseline=$1; $0.update()
            }
            toggle(L("Match preview exposure"),d.matchPreview && camera.previewEV != nil,
                   enabled:camera.previewEV != nil,readout:camera.previewEV.map { String(format:"%+.2f EV",$0) },
                   tip:camera.previewEV == nil ? L("Camera preview unavailable"):nil) {
                $0.recipe.develop.matchPreview=$1; $0.update()
            }
            toggle(L("Highlight recovery"),camera.recoverySupported && d.recoverHighlights,
                   enabled:camera.recoverySupported,
                   tip:camera.recoverySupported ? nil:L("Recovery control is unavailable for this decoder.")) {
                $0.recipe.develop.recoverHighlights=$1; $0.update()
            }
        }
        toggle(L("Display contrast · OOTF"),d.useOOTF && !recipe.film.enabled,enabled:!recipe.film.enabled) {
            $0.recipe.develop.useOOTF=$1; $0.update()
        }
    }

    private func lensControls(_ camera:CameraInfo,_ d:Develop) {
        let title=L("Lens correction")
        switch camera.lensSupport {
        case .unavailable:
            if pro { toggle(title,false,enabled:false,readout:L("No match")) { _,_ in } }
        case .managed:
            if pro { toggle(title,true,enabled:false,readout:L("Managed by OS")) { _,_ in } }
        case .apple:
            toggle(title,d.lensCorrection,readout:"Apple") {
                $0.recipe.develop.lensCorrection=$1; $0.update()
            }
        case let .profile(name,distortion,shading,managedShading):
            let selected=(distortion && d.correctDistortion) || (shading && d.correctVignetting)
            let enabled=d.lensCorrection && selected
            toggle(title,enabled,readout:camera.lensSource,tip:name) { inspector,on in
                inspector.recipe.develop.lensCorrection=on
                if on && !selected {
                    if distortion { inspector.recipe.develop.correctDistortion=true }
                    if shading { inspector.recipe.develop.correctVignetting=true }
                }
                inspector.update(true)
            }
            guard pro else { return }
            if distortion {
                toggle(L("Distortion correction"),d.correctDistortion,enabled:enabled,tip:name) {
                    $0.recipe.develop.correctDistortion=$1; $0.update(true)
                }
            }
            if managedShading {
                toggle(L("Vignetting correction"),true,enabled:false,readout:L("Managed by OS"),tip:name) { _,_ in }
            } else if shading {
                let label=camera.matchesPeripheralLight ? L("Match peripheral brightness") : L("Vignetting correction")
                toggle(label,d.correctVignetting,enabled:enabled,tip:name) {
                    $0.recipe.develop.correctVignetting=$1; $0.update(true)
                }
            }
        }
    }

    private func filmControls() {
        let top=section("02",L("Film simulation"))
        let film=recipe.film
        let control=Switch(film.enabled) { [weak self] on in self?.recipe.film.enabled=on; self?.update(true) }
        control.controlSize=pro ? .mini:.small
        control.setAccessibilityLabel(L("Film simulation"))
        sheet.put(control,inset+span-35,top+5,34,22).autoresizingMask = .minXMargin
        guard film.enabled || !pro else { return }
        let films=Stock.menuOrder
        guard !films.isEmpty else { hint(L("Missing film data.")); return }
        let i=films.firstIndex(where:{$0.id==film.stockID}) ?? 0
        let negative=films[i].negative
        let titles=films.map { stock in
            let type=stock.monochrome ? L("High contrast B&W") : (stock.negative ? L("Negative"):L("Reversal"))
            return stock.name+"   ·   "+type
        }
        let boundaries=IndexSet(films.indices.dropFirst().filter { films[$0-1].brand != films[$0].brand })
        menu("",titles,i,separators:boundaries,enabled:film.enabled) {
            $0.recipe.film.stockID=films[$1].id; $0.update(true)
        }
        if negative {
            if pro {
                menu(L("ADX10 output"),["ACES 2 HDR",L("Linear BT.2020")],film.fullACES ? 0:1) {
                    $0.recipe.film.fullACES=$1==0; $0.update(true)
                }
                toggle(L("Quantize ADX10 to 10 bits"),film.strictADX,tip:L("Code values above 1023 will clip.")) {
                    $0.recipe.film.strictADX=$1; $0.update()
                }
                if film.fullACES {
                    let peaks=[500,1000,2000,4000]
                    menu(L("ACES peak"),peaks.map{"\($0) nit"},peaks.firstIndex(of:film.acesPeak) ?? 1) {
                        $0.recipe.film.acesPeak=peaks[$1]; $0.update()
                    }
                }
            }
        } else {
            num(L("Light box"),film.lightboxNits,203...4000,unit:"nit",enabled:film.enabled,
                tip:L("D50 transmission scan. No ADX10 or ACES output transform.")) { $0.recipe.film.lightboxNits=$1 }
        }
        if pro && !films[i].monochrome {
            toggle(L("Balance neutral gray"),film.neutralBalance) { $0.recipe.film.neutralBalance=$1; $0.update() }
        }
        divider(5)
        textureControls()
    }

    private func textureControls() {
        let t=recipe.film.texture
        toggle(L("Film texture"),t.enabled,enabled:recipe.film.enabled,
               detail:pro ? nil:L("Grain, halation, MTF")) { $0.recipe.film.texture.enabled=$1; $0.update(true) }
        if !pro {
            let formats=FilmFormat.allCases
            let preset=formats.firstIndex { $0.rawValue==t.formatMM }
            // Keep a custom Pro width intact. It is a readout, not a sixth preset.
            let names=formats.map { $0.title }
            let popup=Popup(names,selected:preset ?? 0) { [weak self] i in
                guard let self, formats.indices.contains(i) else { return }
                self.recipe.film.texture.formatMM=formats[i].rawValue
                self.update()
            }
            if preset==nil {
                popup.addItem(withTitle:String(format:"%.2f mm",t.formatMM))
                popup.selectItem(at:formats.count)
                popup.lastItem?.isHidden=true
            }
            popup.font = .systemFont(ofSize:bodySize)
            popup.isEnabled=recipe.film.enabled && t.enabled
            popup.setAccessibilityLabel(L("Format"))
            sheet.put(label(L("Format"),bodySize,popup.isEnabled ? Palette.text:Palette.quiet),inset,y+5,102,18)
            sheet.put(popup,inset+101,y,span-98,27).autoresizingMask = .width
            y+=row+1
            return
        }
        guard t.enabled else { return }
        let scale=label("",10.5,Palette.dim,.medium,mono:true,align:.right)
        func updateScale(_ mm:Float) { scale.stringValue=fmt("Scale %.2f×",FilmFormat.standard.rawValue/mm) }
        updateScale(t.formatMM)
        sheet.put(label(L("Film texture settings"),11,Palette.dim,.semibold),inset,y+3,140,18)
        sheet.put(scale,inset+140,y+3,span-174,18).autoresizingMask = .width
        actionButton(L("Reset film texture"),"arrow.counterclockwise",at:y-5) {
            $0.recipe.film.texture=FilmTexture()
            $0.update(true)
        }
        y+=24
        num(L("Film format"),t.formatMM,FilmTexture.formatRange,2,0.01,unit:"mm",tip:L("Film format · Long edge")) {
            $0.recipe.film.texture.formatMM=$1
            updateScale($1)
        }
        toggle(L("Film MTF"),t.mtf,tip:L("Film MTF replaces emulsion scatter and follows the film format.")) {
            $0.recipe.film.texture.mtf=$1; $0.update(true)
        }
        toggle(L("Halation"),t.halation,tip:L("Reflection")) {
            $0.recipe.film.texture.halation=$1; $0.update(true)
        }
        if t.halation {
            num(L("Reflection"),t.halationStrength,0...10,2,0.05,unit:"×",tip:L("Reflection strength")) {
                $0.recipe.film.texture.halationStrength=$1
            }
            num(L("Reflection radius"),t.halationScale,0.1...4,2,0.05,unit:"×") {
                $0.recipe.film.texture.halationScale=$1
            }
            if !t.mtf {
                num(L("Emulsion scatter"),t.scatter,0...1,2,0.01) { $0.recipe.film.texture.scatter=$1 }
            }
        }
        toggle(L("Film grain"),t.grain,tip:L("Smaller formats show more grain.")) {
            $0.recipe.film.texture.grain=$1; $0.update(true)
        }
        if t.grain {
            num(L("Grain strength"),t.grainStrength,0...3,2,0.05,unit:"×") { $0.recipe.film.texture.grainStrength=$1 }
            num(L("Particle area"),t.grainArea,0.01...2,2,0.01,unit:"µm²",log:true) { $0.recipe.film.texture.grainArea=$1 }
        }
    }

    private func readout(_ name:String,_ value:String) {
        sheet.put(label(name,bodySize),inset,y+2,100,18)
        sheet.put(label(value,bodySize-0.5,Palette.dim),inset+104,y+2,span-104,18).autoresizingMask = .width
        y+=23
    }

    private func outputControls() {
        let top=section("03",L("HDR export"))
        if pro {
            actionButton(L("Tone mapping details"),"info.circle",at:top) { $0.showNotes() }
        }
        let o=recipe.output.resolved
        let native=o.delivery != .ultraJPEG
        let formats=Delivery.allCases
        menu(L("File format"),formats.map(\.rawValue),formats.firstIndex(of:o.delivery)!,
             tip:native ? L("Apple Adaptive HDR · Display P3"):
                          L("ISO 21496-1 + Adobe XMP · P3 D65 · γ 2.2")) { me,i in
            let previous=me.recipe.output
            if previous.delivery == .appleHEIC { me.heicQuality=previous.quality }
            else { me.jpegQuality=previous.quality }
            me.recipe.output.delivery=formats[i]
            me.recipe.output.quality=formats[i] == .appleHEIC ? me.heicQuality:me.jpegQuality
            me.update(true)
        }
        if !native {
            menu(L("Gain map"),[L("RGB · Color"),L("Mono · Luminance")],o.mono ? 1:0) { me,i in
                me.recipe.output.mono = i==1
                if i==1 { me.recipe.output.forceRGB=false; me.recipe.output.grayBase=false }
                me.update(true)
            }
        } else {
            readout(L("Gain map"),L("Mono · Display P3"))
        }
        sizing.show(o,camera,large:!pro)
        sheet.put(sizing,inset,y,span,sizing.height).autoresizingMask = .width
        y+=sizing.height+5
        if pro || o.delivery != .appleHEIC {
            num(o.delivery == .appleHEIC ? L("HEIC quality"):L("JPEG quality"),Float(o.quality),0...100) {
                $0.recipe.output.quality=Int($1)
            }
        }
        if pro {
            toggle(L("Preview at export resolution"),proofAtExportSize) {
                $0.proofAtExportSize=$1; $0.proofChanged()
            }
            num(L("HDR peak"),o.peak,o.delivery.minimumPeak...10000,unit:"nit",log:true,
                tip:L("HDR diffuse white · 203 nit")) { $0.recipe.output.peak=$1 }
        }
        if o.pass == .one {
            if pro { baseControls(o) }
            if o.tone == .rcm {
                num(L("SDR adaptation"),o.adaptation,0.01...30,2,0.01,unit:"nit",
                    reset:(L("Reset SDR adaptation"),Output().adaptation)) { $0.recipe.output.adaptation=$1 }
            }
        } else if pro {
            readout(L("SDR tone map"),"Reinhard · 203 nit")
        }
        if pro {
            divider()
            advancedControls(o,native:native)
        }
    }

    private func baseControls(_ o:Output) {
        let tones=Tone.allCases
        menu(L("SDR tone map"),tones.map { L($0.rawValue) },tones.firstIndex(of:o.tone)!) {
            $0.recipe.output.tone=tones[$1]; $0.update(true)
        }
        num(L("SDR white"),o.white,40...400,unit:"nit",open:true,tip:L("SDR tone map white")) {
            $0.recipe.output.white=$1
        }
        let width=(span-6)/2
        for (i,nits) in [120,203].enumerated() {
            let title=nits==120 ? L("120 nit · Default"):L("203 nit · Match")
            let button=Button(title,"",.raised) { [weak self] in
                self?.recipe.output.white=Float(nits)
                self?.update(true)
            }
            button.font = .systemFont(ofSize:10.5,weight:.medium)
            sheet.put(button,inset+CGFloat(i)*(width+6),y,width,21)
            button.autoresizingMask = i==0 ? [.width,.maxXMargin]:[.minXMargin,.width]
        }
        y+=26
    }

    private func advancedControls(_ o:Output,native:Bool) {
        if !native {
            menu(L("Encoder path"),Pass.allCases.map(\.rawValue),o.pass == .one ? 0:1) { me,i in
                me.recipe.output.pass=Pass.allCases[i]
                if i==1 { me.recipe.output.grayBase=false }
                me.update(true)
            }
        }
        menu(L("Pipeline"),["LUT",L("Parametric")],o.pipeline == .lut ? 0:1) {
            $0.recipe.output.pipeline=Pipeline.allCases[$1]; $0.update()
        }
        menu(L("P3 gamut"),[L("ACES 1.3 compress"),L("Clip")],o.gamut == .compress ? 0:1) {
            $0.recipe.output.gamut=Gamut.allCases[$1]; $0.update()
        }
        if !native {
            num(L("Gain map divisor"),Float(o.mapScale),1...128) { $0.recipe.output.mapScale=Int($1) }
            num(L("Gain map gamma"),o.gamma,0.1...5,2,0.01,open:true) { $0.recipe.output.gamma=$1 }
            toggle(L("Force RGB metadata"),o.rgbMetadata,enabled:!o.mono && !o.grayBase) {
                $0.recipe.output.forceRGB=$1; $0.update()
            }
            toggle(L("B&W SDR · Color HDR"),o.grayBase,enabled:!o.mono && o.pass == .one) {
                $0.recipe.output.grayBase=$1; $0.update(true)
            }
        }
        num(L("Parallel jobs"),Float(o.parallel),1...8) { $0.recipe.output.parallel=Int($1) }
        toggle(L("Overwrite existing files"),o.overwrite) { $0.recipe.output.overwrite=$1; $0.update() }
        toggle(L("Detailed timing log"),o.verbose) { $0.recipe.output.verbose=$1; $0.update() }
    }

    private func rebuild() {
        let old=viewport.contentView.bounds.origin.y
        sheet.subviews.forEach { $0.removeFromSuperview() }
        y=0
        rawControls()
        filmControls()
        outputControls()
        // A legacy scroll bar consumes part of the clip width. Let AppKit
        // size the document and its flexible rows, preserving focus and edits.
        sheet.frame.size.height=y+8
        viewport.contentView.scroll(to:.init(x:0,y:max(0,min(old,sheet.frame.height-viewport.contentSize.height))))
        viewport.reflectScrolledClipView(viewport.contentView)
    }
}

/// The preset and custom field can represent the same number. Keep the
/// editing mode and the last typed value independent of the exported length.
private final class SizeOptions: Surface {
    private let presets=[2048,3072,4096]
    private let choices=NSSegmentedControl()
    private let dimensions=label("",10.5,Palette.dim,.medium,mono:true,align:.right)
    private let span:CGFloat
    private var camera:CameraInfo?
    private var lastCustom=2048
    private var customIndex:Int { presets.count+1 }
    var onChange: (Int?,Bool)->Void = { _,_ in }
    private let title=label(L("Photo size"))
    private var custom:Bool { choices.selectedSegment==customIndex }
    var height:CGFloat { custom ? 74:46 }
    private lazy var edge=Numeric(width:span,name:L("Long edge"),value:2048,range:256...8192,
                                  log:true,unit:"px",typedRange:1...65535) { [weak self] v in
        guard let self, self.choices.selectedSegment==self.customIndex else { return }
        self.lastCustom=Int(v)
        self.refresh(Int(v))
        self.onChange(Int(v),false)
    }

    init(width:CGFloat) {
        span=width
        super.init()
        frame.size=NSSize(width:width,height:73)
        put(title,0,2,92,18)
        put(dimensions,93,2,width-93,18).autoresizingMask = .width
        dimensions.toolTip=L("Keep aspect ratio · Never enlarge")
        choices.trackingMode = .selectOne
        choices.controlSize = .small
        choices.segmentStyle = .rounded
        choices.selectedSegmentBezelColor=Palette.active
        choices.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
        let names=[L("Original"),"2K","3K","4K",L("Custom")]
        choices.segmentCount=names.count
        for (i,name) in names.enumerated() {
            choices.setLabel(name,forSegment:i)
            let description = i==0 ? L("Original size") : i==customIndex ? L("Custom long edge") : L("Long edge")+" · "+String(presets[i-1])+" px"
            choices.setToolTip(description,forSegment:i)
        }
        choices.setAccessibilityLabel(L("Photo size"))
        choices.target=self
        choices.action=#selector(chooseSize)
        put(choices,-2,21,width+4,24).autoresizingMask = .width

    }
    required init?(coder:NSCoder) { fatalError() }

    func show(_ output:Output, _ info:CameraInfo?,large:Bool) {
        choices.font = .monospacedDigitSystemFont(ofSize:large ? 12:11,weight:.medium)
        title.font = .systemFont(ofSize:large ? 12.5:11.5)
        camera=info
        if let value=output.longEdge {
            if let index=presets.firstIndex(of:value),
               !(choices.selectedSegment==customIndex && lastCustom==value) {
                choices.selectedSegment=index+1
            } else {
                choices.selectedSegment=customIndex
                lastCustom=value
            }
        } else { choices.selectedSegment=0 }
        refresh(output.longEdge)
    }

    @objc private func chooseSize() {
        let i=choices.selectedSegment
        guard i>=0 else { return }
        let chosen:Int? = i==0 ? nil:(i==customIndex ? lastCustom:presets[i-1])
        refresh(chosen)
        onChange(chosen,true)
    }

    private func refresh(_ value:Int?) {
        guard custom else {
            edge.removeFromSuperview()
            refreshDimensions(value)
            return
        }
        if edge.superview==nil { put(edge,0,49,span,23).autoresizingMask = .width }
        let original=camera.map { max($0.width,$0.height) }
        if let pixels=value ?? original { edge.set(Float(pixels)) }
        else { edge.showUnavailable() }
        refreshDimensions(value)
    }
    private func refreshDimensions(_ value:Int?) {
        if let camera {
            var output=Output()
            output.longEdge=value
            let size=output.dimensions(width:camera.width,height:camera.height)
            dimensions.stringValue="\(size.width) × \(size.height) px"
        } else {
            dimensions.stringValue=value.map { "\(L("Long edge")) \($0) px" } ?? L("Original size")
        }
    }
}

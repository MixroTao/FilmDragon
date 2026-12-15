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
    private let viewport=NSScrollView()
    private let sheet=Surface(color:Palette.panel)
    private let sizing=SizeOptions(width:Inspector.width-2*Inspector.margin)
    private let scope=Scope()
    private let light=label("",10.5,Palette.dim,.medium,mono:true,align:.right)
    private var y:CGFloat=0
    private var jpegQuality=Output().quality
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
        put(Surface(color:Palette.line),0,headerHeight-1,Self.width,1)
        viewport.drawsBackground=false
        viewport.hasVerticalScroller=true
        viewport.autohidesScrollers=true
        viewport.scrollerStyle = .overlay
        viewport.horizontalScrollElasticity = .none
        viewport.frame=NSRect(x:0,y:headerHeight,width:Self.width,height:1)
        viewport.documentView=sheet
        addSubview(viewport)
        sizing.onChange={ [weak self] edge in
            self?.recipe.output.longEdge=edge
            self?.update()
        }
        display(recipe,nil)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        viewport.frame=NSRect(x:0,y:headerHeight,width:bounds.width,height:max(0,bounds.height-headerHeight))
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
        sheet.put(label(title,12.5,Palette.text,.semibold),inset+22,y+7,114,20)
        y+=32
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
    private func toggle(_ name:String,_ value:Bool,readout:String?=nil,
                        tip:String?=nil,_ action:@escaping(Inspector,Bool)->Void) {
        let title=sheet.put(label(name,11.5,Palette.text),inset,y+3,span-(readout == nil ? 35:130),19)
        title.autoresizingMask = .width
        if let readout {
            let field=label(readout,11,Palette.dim,.medium,mono:true,align:.right)
            sheet.put(field,inset+span-127,y+3,84,19).autoresizingMask = .minXMargin
        }
        let control=Switch(value) { [weak self] on in if let self { action(self,on) } }
        control.setAccessibilityLabel(name)
        title.toolTip=tip
        control.toolTip=tip
        sheet.put(control,inset+span-33,y,30,21).autoresizingMask = .minXMargin
        y+=23
    }
    private func menu(_ name:String,_ titles:[String],_ selected:Int,tip:String?=nil,
                      _ action:@escaping(Inspector,Int)->Void) {
        let width:CGFloat = name.isEmpty ? 0:104
        if width>0 { sheet.put(label(name),inset,y+4,width-2,18).toolTip=tip }
        let popup=Popup(titles,selected:selected) { [weak self] i in if let self { action(self,i) } }
        popup.setAccessibilityLabel(name.isEmpty ? L("Film stock"):name)
        popup.toolTip=tip
        sheet.put(popup,inset+width-3,y,span-width+6,24).autoresizingMask = .width
        y+=27
    }
    private func num(_ name:String,_ value:Float,_ range:ClosedRange<Float>,_ digits:Int=0,_ by:Float=1,
                     unit:String="",log:Bool=false,open:Bool=false,axis:Numeric.Axis = .normal,
                     tip:String?=nil,_ action:@escaping(Inspector,Float)->Void) {
        let n=Numeric(width:span,name:name,value:value,range:range,digits:digits,step:by,log:log,openRange:open,
                      unit:unit,axis:axis) { [weak self] v in
            guard let self else { return }
            action(self,v)
            self.update()
        }
        n.toolTip=tip
        sheet.put(n,inset,y,span,23).autoresizingMask = .width
        y+=26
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
        if let camera {
            // Core Image already applies the baseline. The sum is only a readout.
            let enabled=d.useBaseline && d.matchPreview
            let ev=camera.baseline+(camera.previewEV ?? 0)
            toggle(L("Match preview exposure"),enabled,readout:enabled ? String(format:"%+.2f EV",ev):nil,
                   tip:camera.previewEV == nil ? L("Camera preview unavailable"):nil) {
                $0.recipe.develop.useBaseline=$1
                $0.recipe.develop.matchPreview=$1
                $0.update(true)
            }
        }
    }

    private func filmControls() {
        let top=section("02",L("Film simulation"))
        let film=recipe.film
        let control=Switch(film.enabled) { [weak self] on in self?.recipe.film.enabled=on; self?.update(true) }
        control.setAccessibilityLabel(L("Film simulation"))
        sheet.put(control,inset+span-33,top+5,30,21).autoresizingMask = .minXMargin
        guard film.enabled else { return }
        let films=Stock.catalog.sorted { a,b in a.negative==b.negative ? a.name<b.name : a.negative }
        guard !films.isEmpty else { hint(L("Missing film data.")); return }
        let i=films.firstIndex(where:{$0.id==film.stockID}) ?? 0
        let negative=films[i].negative
        let titles=films.map { stock in
            let type=stock.monochrome ? L("High contrast B&W") : (stock.negative ? L("Negative"):L("Reversal"))
            return stock.name+"   ·   "+type
        }
        menu("",titles,i) {
            $0.recipe.film.stockID=films[$1].id; $0.update(true)
        }
        if negative {
            let peaks=[500,1000,2000,4000]
            menu(L("ACES peak"),peaks.map{"\($0) nit"},peaks.firstIndex(of:film.acesPeak) ?? 1) {
                $0.recipe.film.acesPeak=peaks[$1]; $0.update()
            }
        } else {
            num(L("Light box"),film.lightboxNits,203...4000,unit:"nit",
                tip:L("D50 transmission scan. No ADX10 or ACES output transform.")) { $0.recipe.film.lightboxNits=$1 }
        }
        divider(5)
        textureControls()
    }

    private func textureControls() {
        let t=recipe.film.texture
        sheet.put(label(L("Film texture"),11,Palette.dim,.semibold),inset,y+3,90,18)
        let scale=label("",10.5,Palette.dim,.medium,mono:true,align:.right)
        func updateScale(_ mm:Float) { scale.stringValue=fmt("Scale %.2f×",35/mm) }
        updateScale(t.formatMM)
        scale.toolTip=L("Film format · Long edge")
        sheet.put(scale,inset+90,y+3,span-124,18).autoresizingMask = .width
        actionButton(L("Reset film texture"),"arrow.counterclockwise",at:y-5) {
            $0.recipe.film.texture=FilmTexture()
            $0.update(true)
        }
        y+=24
        num(L("Film format"),t.formatMM,8...120,unit:"mm",tip:L("Film format · Long edge")) {
            $0.recipe.film.texture.formatMM=$1
            updateScale($1)
        }
        toggle(L("Halation"),t.halation,tip:L("Reflection")) {
            $0.recipe.film.texture.halation=$1; $0.update(true)
        }
        if t.halation {
            num(L("Reflection"),t.halationStrength,0...10,2,0.05,unit:"×",tip:L("Reflection strength")) {
                $0.recipe.film.texture.halationStrength=$1
            }
        }
        toggle(L("Film grain"),t.grain,tip:L("Smaller formats show more grain.")) {
            $0.recipe.film.texture.grain=$1; $0.update(true)
        }
        if t.grain {
            num(L("Grain strength"),t.grainStrength,0...3,2,0.05,unit:"×") { $0.recipe.film.texture.grainStrength=$1 }
        }
    }

    private func readout(_ name:String,_ value:String) {
        sheet.put(label(name),inset,y+2,100,18)
        sheet.put(label(value,11,Palette.dim),inset+104,y+2,span-104,18).autoresizingMask = .width
        y+=23
    }

    private func outputControls() {
        section("03",L("HDR export"))
        let o=recipe.output.resolved
        let native=o.delivery != .ultraJPEG
        let formats=Delivery.allCases
        menu(L("File format"),formats.map(\.rawValue),formats.firstIndex(of:o.delivery)!,
             tip:native ? L("Apple Adaptive HDR · Display P3"):
                          L("ISO 21496-1 + Adobe XMP · P3 D65 · γ 2.2")) { me,i in
            if o.delivery != .appleHEIC { me.jpegQuality=o.quality }
            me.recipe.output.delivery=formats[i]
            me.recipe.output.quality=formats[i] == .appleHEIC ? Output().quality:me.jpegQuality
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
        sizing.show(o,camera)
        sheet.put(sizing,inset,y,span,73).autoresizingMask = .width
        y+=77
        if o.delivery != .appleHEIC {
            num(L("JPEG quality"),Float(o.quality),0...100) { $0.recipe.output.quality=Int($1) }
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
        num(L("RCM adaptation"),o.adaptation,0.01...30,2,0.01,unit:"nit") { $0.recipe.output.adaptation=$1 }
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
    var onChange: (Int?)->Void = { _ in }
    private lazy var edge=Numeric(width:span,name:L("Long edge"),value:2048,range:256...8192,
                                  log:true,unit:"px",typedRange:1...65535) { [weak self] v in
        guard let self, self.choices.selectedSegment==self.customIndex else { return }
        self.lastCustom=Int(v)
        self.refresh(Int(v))
        self.onChange(Int(v))
    }

    init(width:CGFloat) {
        span=width
        super.init()
        frame.size=NSSize(width:width,height:73)
        put(label(L("Photo size")),0,2,92,18)
        put(dimensions,93,2,width-93,18).autoresizingMask = .width
        dimensions.toolTip=L("Keep aspect ratio · Never enlarge")
        choices.trackingMode = .selectOne
        choices.controlSize = .small
        choices.segmentStyle = .rounded
        choices.selectedSegmentBezelColor=Palette.active
        choices.font = .monospacedDigitSystemFont(ofSize:11,weight:.medium)
        let names=[L("Original")]+presets.map(String.init)+[L("Custom")]
        choices.segmentCount=names.count
        for (i,name) in names.enumerated() {
            choices.setLabel(name,forSegment:i)
            let description = i==0 ? L("Original size") : i==customIndex ? L("Custom long edge") : L("Long edge")+" · "+name+" px"
            choices.setToolTip(description,forSegment:i)
        }
        choices.setAccessibilityLabel(L("Photo size"))
        choices.target=self
        choices.action=#selector(chooseSize)
        put(choices,-2,21,width+4,24).autoresizingMask = .width
        put(edge,0,49,width,23).autoresizingMask = .width
    }
    required init?(coder:NSCoder) { fatalError() }

    func show(_ output:Output, _ info:CameraInfo?) {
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
        onChange(chosen)
    }

    private func refresh(_ value:Int?) {
        edge.isEnabled=choices.selectedSegment==customIndex
        let original=camera.map { max($0.width,$0.height) }
        if let pixels=value ?? original { edge.set(Float(pixels)) }
        else { edge.showUnavailable() }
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

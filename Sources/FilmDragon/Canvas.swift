import AppKit
import QuartzCore
#if SWIFT_PACKAGE
import FilmCore
#endif

// Both the canvas and the loupe display the same decoded proof images. Keep
// the HDR display policy on the image layer, independent of any glass material.
private func imageLayer(hdr:Bool) -> CALayer {
    let layer=CALayer()
    layer.actions=["contents":NSNull(),"bounds":NSNull(),"position":NSNull()]
    if hdr {
        layer.contentsFormat = .RGBA16Float
        layer.toneMapMode = .ifSupported
        if #available(macOS 26.0,*) { layer.preferredDynamicRange = .high }
        else { layer.wantsExtendedDynamicRangeContent=true }
    } else { layer.toneMapMode = .never }
    return layer
}

final class PhotoLoupe:Surface {
    private let aperture=Surface(color:Palette.back)
    let hdr=imageLayer(hdr:true),sdr=imageLayer(hdr:false)
    private let wipe=CALayer()
    private let glass:NSView
    private let readout=label("",10.5,.white,.medium,mono:true,align:.center)
    private(set) var diameter:CGFloat=184
    private(set) var magnification:CGFloat=2

    init() {
        if #available(macOS 26.0,*) {
            let view=NSGlassEffectView(frame:.zero)
            view.style = .clear
            glass=view
        } else {
            let view=NSVisualEffectView(frame:.zero)
            view.material = .hudWindow
            view.blendingMode = .withinWindow
            view.state = .active
            view.wantsLayer=true
            view.layer?.masksToBounds=true
            view.layer?.borderColor=NSColor.white.withAlphaComponent(0.55).cgColor
            view.layer?.borderWidth=1
            glass=view
        }
        super.init(color:.clear)
        isHidden=true
        setAccessibilityElement(false)
        layer?.shadowColor=NSColor.black.cgColor
        layer?.shadowOpacity=0.38
        layer?.shadowRadius=10
        layer?.shadowOffset=CGSize(width:0,height:-3)
        addSubview(glass)
        // The opaque aperture sits above the glass so only the rim refracts light.
        aperture.layer?.masksToBounds=true
        aperture.layer?.contentsFormat = .RGBA16Float
        aperture.stroke(NSColor.white.withAlphaComponent(0.36),0.75)
        addSubview(aperture)
        aperture.layer?.addSublayer(sdr)
        aperture.layer?.addSublayer(hdr)
        wipe.backgroundColor=NSColor.white.cgColor
        readout.wantsLayer=true
        readout.layer?.backgroundColor=NSColor.black.withAlphaComponent(0.65).cgColor
        readout.layer?.cornerRadius=8
        readout.isHidden=true
        addSubview(readout)
        resize(to:diameter)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func hitTest(_ point:NSPoint) -> NSView? { nil }

    private func resize(to size:CGFloat) {
        frame.size=CGSize(width:size,height:size)
        glass.frame=bounds
        if #available(macOS 26.0,*),let view=glass as? NSGlassEffectView {
            view.cornerRadius=size/2
        } else { glass.layer?.cornerRadius=size/2 }
        layer?.shadowPath=CGPath(ellipseIn:bounds,transform:nil)
        aperture.frame=bounds.insetBy(dx:8,dy:8)
        aperture.layer?.cornerRadius=aperture.bounds.width/2
        readout.frame=CGRect(x:bounds.midX-22,y:size-34,width:44,height:16)
    }
    func adjustDiameter(_ delta:CGFloat) {
        diameter=min(420,max(100,diameter+delta*0.16))
    }
    func adjustMagnification(_ delta:CGFloat) {
        magnification=min(4,max(1,magnification*exp(delta*0.55)))
        readout.stringValue="\(Int((magnification*100).rounded()))%"
        readout.isHidden=false
        NSObject.cancelPreviousPerformRequests(withTarget:self,selector:#selector(hideReadout),object:nil)
        perform(#selector(hideReadout),with:nil,afterDelay:0.85,inModes:[.common])
    }
    @objc func hideReadout() { readout.isHidden=true }

    func display(at point:CGPoint,in canvas:CGRect,image:CGRect,mode:Int,divider:CGFloat) {
        // Keep the entire rim on screen even when inspecting a corner. The
        // center always samples the point under the cursor, including after pan.
        let size=min(diameter.rounded(),floor(min(canvas.width,canvas.height)))
        if size != bounds.width { resize(to:size) }
        let radius=size/2
        let x=min(canvas.maxX-radius,max(canvas.minX+radius,point.x))
        let y=min(canvas.maxY-radius,max(canvas.minY+radius,point.y))
        setFrameOrigin(CGPoint(x:round(x-radius),y:round(y-radius)))
        let m=magnification
        let target=CGRect(x:aperture.bounds.midX+(image.minX-point.x)*m,
                          y:aperture.bounds.midY+(image.minY-point.y)*m,
                          width:image.width*m,height:image.height*m)
        hdr.frame=target
        sdr.frame=target
        hdr.isHidden=mode==1
        sdr.isHidden=mode==0
        if mode==2 {
            wipe.frame=CGRect(x:0,y:0,width:(divider-image.minX)*m,height:target.height)
            if hdr.mask == nil { hdr.mask=wipe }
        } else if hdr.mask != nil { hdr.mask=nil }
    }
}

final class Canvas: Surface {
    enum Zoom {
        case fit,actual,double
        var title:String {
            switch self { case .fit: return ""; case .actual: return "100%"; case .double: return "200%" }
        }
    }
    override var acceptsFirstResponder:Bool { true }
    var open: ()->Void = {}
    var receive: ([URL])->Void = { _ in }
    var zoomChanged: (Zoom)->Void = { _ in }
    private let full=imageLayer(hdr:true), base=imageLayer(hdr:false), wipe=CALayer(), line=CALayer()
    let loupe=PhotoLoupe()
    private(set) var loupeEnabled=false
    var loupeChanged:(Bool)->Void = { _ in }
    private var hoverPoint:CGPoint?
    private var dragging=false
    private static let lensCursor=NSCursor(image:NSImage(size:NSSize(width:2,height:2),flipped:false) { _ in true },
                                           hotSpot:.zero)
    private let grab=NSImageView()
    private lazy var importButton:Button = {
        let button=Button(L("Click or drag files to import RAW"),"",.primary) { [weak self] in self?.open() }
        let textWidth=button.title.size(withAttributes:[.font:button.font ?? NSFont.systemFont(ofSize:12)]).width
        button.setFrameSize(NSSize(width:ceil(textWidth)+44,height:32))
        return button
    }()
    private let hdrTag=label("HDR",11,.white,.bold,align:.center)
    private let sdrTag=label("SDR",11,.white,.bold,align:.center)
    private let placeholder=label("",13,Palette.dim,.medium,align:.center)
    private var photoSize=CGSize.zero
    private var split:CGFloat=0.5
    private(set) var zoom:Zoom = .fit
    private var pan=CGPoint.zero
    private var start=CGPoint.zero
    private var draggingSeparator=false
    private(set) var imageRect=CGRect.zero
    var mode=0 { didSet { needsLayout=true } }
    var empty=true { didSet { importButton.isHidden = !empty; layer?.backgroundColor=(empty ? Palette.empty:Palette.back).cgColor } }

    init() {
        super.init(color:Palette.empty)
        layer?.masksToBounds=true
        for layer in [wipe,line] { layer.actions=["contents":NSNull(),"bounds":NSNull(),"position":NSNull()] }
        layer?.addSublayer(base)
        layer?.addSublayer(full)
        wipe.backgroundColor=NSColor.white.cgColor
        line.backgroundColor=NSColor.white.withAlphaComponent(0.9).cgColor
        layer?.addSublayer(line)
        grab.image=symbol("arrow.left.and.right.circle.fill",23)
        grab.contentTintColor = .white
        grab.wantsLayer=true
        grab.layer?.shadowOpacity=0.6
        grab.layer?.shadowRadius=4
        addSubview(grab)
        for tag in [hdrTag,sdrTag] {
            tag.wantsLayer=true
            tag.drawsBackground=true
            tag.backgroundColor=NSColor.black.withAlphaComponent(0.58)
            tag.layer?.cornerRadius=4
            addSubview(tag)
        }
        addSubview(placeholder)
        addSubview(importButton)
        addSubview(loupe)
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.inVisibleRect,.activeInKeyWindow,
                        .mouseEnteredAndExited],owner:self,userInfo:nil))
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder:NSCoder) { fatalError() }

    func clear(_ text:String="") {
        photoSize = .zero
        imageRect = .zero
        dragging=false
        draggingSeparator=false
        updateLoupe()
        full.contents=nil
        base.contents=nil
        placeholder.stringValue=text
        resetZoom()
    }
    func setImages(hdr:CGImage, sdr:CGImage) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        full.contents=hdr
        base.contents=sdr
        if !loupe.isHidden { loupe.hdr.contents=hdr; loupe.sdr.contents=sdr }
        photoSize=CGSize(width:hdr.width,height:hdr.height)
        placeholder.stringValue=""
        CATransaction.commit()
        needsLayout=true
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout=true
    }
    override func layout() {
        super.layout()
        let size=importButton.frame.size
        importButton.setFrameOrigin(NSPoint(x:round(bounds.midX-size.width/2),y:round(bounds.midY-size.height/2)))
        placeholder.isHidden=placeholder.stringValue.isEmpty
        placeholder.frame=CGRect(x:20,y:bounds.midY-12,width:bounds.width-40,height:30)
        let visible=photoSize.width>0
        let compare=visible && mode==2
        full.isHidden = !visible || mode==1
        base.isHidden = !visible || mode==0
        for view in [hdrTag,sdrTag,grab] { view.isHidden = !compare }
        line.isHidden = !compare
        guard visible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // At 100%, one decoded proof pixel occupies one physical display pixel.
        let backing=window?.backingScaleFactor ?? 1
        let w,h:CGFloat
        if zoom == .fit {
            let fit=min((bounds.width-20)/photoSize.width,(bounds.height-16)/photoSize.height)
            w=round(fit*photoSize.width)
            h=round(fit*photoSize.height)
        } else {
            let scale=(zoom == .actual ? 1:2)/backing
            w=photoSize.width*scale
            h=photoSize.height*scale
        }
        let dx=max(0,(w-bounds.width)/2), dy=max(0,(h-bounds.height)/2)
        pan.x=min(dx,max(-dx,pan.x)); pan.y=min(dy,max(-dy,pan.y))
        func align(_ value:CGFloat) -> CGFloat { round(value*backing)/backing }
        let r=CGRect(x:align(bounds.midX-w/2+pan.x),y:align(bounds.midY-h/2+pan.y),width:w,height:h)
        if r != imageRect && !loupe.isHidden { window?.invalidateCursorRects(for:self) }
        imageRect=r
        full.frame=r; base.frame=r
        full.mask=compare ? wipe:nil
        if compare {
            let visibleRect=r.intersection(bounds)
            let x=round(visibleRect.minX+split*visibleRect.width)
            wipe.frame=CGRect(x:0,y:0,width:x-r.minX,height:r.height)
            line.frame=CGRect(x:x,y:visibleRect.minY,width:1,height:visibleRect.height)
            grab.frame=CGRect(x:x-14,y:visibleRect.midY-14,width:28,height:28)
            hdrTag.frame=CGRect(x:visibleRect.minX+10,y:visibleRect.minY+10,width:43,height:16)
            sdrTag.frame=CGRect(x:visibleRect.maxX-53,y:visibleRect.minY+10,width:43,height:16)
        }
        updateLoupe()
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        if !loupe.isHidden { addCursorRect(imageRect.intersection(visibleRect),cursor:Self.lensCursor) }
    }
    override func hitTest(_ point:NSPoint) -> NSView? {
        // The labels and compare handle are drawn over the image. Let the
        // canvas receive drags and pointer movement over those views as well.
        let hit=super.hitTest(point)
        return hit != nil && photoSize.width>0 ? self:hit
    }
    func toggleLoupe() {
        loupeEnabled.toggle()
        loupeChanged(loupeEnabled)
        updateLoupe()
    }
    private func updateLoupe() {
        guard loupeEnabled || !loupe.isHidden else { return }
        let p=hoverPoint ?? .zero
        let show=loupeEnabled && hoverPoint != nil && (!dragging || draggingSeparator) && photoSize.width>0 &&
                 imageRect.intersection(bounds).contains(p)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if show {
            loupe.display(at:p,in:bounds,image:imageRect,mode:mode,divider:line.frame.minX)
            if window?.isKeyWindow==true && NSCursor.current !== Self.lensCursor { Self.lensCursor.set() }
        } else if !loupe.isHidden && NSCursor.current === Self.lensCursor {
            NSCursor.arrow.set()
        }
        guard loupe.isHidden==show else { return }
        if !show { loupe.hideReadout() }
        loupe.hdr.contents=show ? full.contents:nil
        loupe.sdr.contents=show ? base.contents:nil
        loupe.isHidden = !show
        window?.invalidateCursorRects(for:self)
    }
    func setHover(_ point:CGPoint?) {
        guard point != nil || hoverPoint != nil else { return }
        hoverPoint=point
        updateLoupe()
    }
    func endHover() {
        dragging=false
        draggingSeparator=false
        setHover(nil)
    }
    override func mouseEntered(with event:NSEvent) { setHover(convert(event.locationInWindow,from:nil)) }
    override func mouseExited(with event:NSEvent) { setHover(nil) }
    private func loupePoint(_ event:NSEvent) -> CGPoint? {
        guard loupeEnabled,!dragging,photoSize.width>0 else { return nil }
        let point=convert(event.locationInWindow,from:nil)
        return imageRect.intersection(bounds).contains(point) ? point:nil
    }
    override func scrollWheel(with event:NSEvent) {
        guard let point=loupePoint(event),event.hasPreciseScrollingDeltas else {
            super.scrollWheel(with:event)
            return
        }
        // Only follow the fingers. Inertia after lifting them must not resize the lens.
        guard event.momentumPhase.isEmpty,event.scrollingDeltaY != 0 else { return }
        let sign:CGFloat=event.isDirectionInvertedFromDevice ? -1:1
        loupe.adjustDiameter(sign*event.scrollingDeltaY)
        setHover(point)
    }
    override func magnify(with event:NSEvent) {
        guard let point=loupePoint(event) else { super.magnify(with:event); return }
        guard event.magnification != 0 else { return }
        loupe.adjustMagnification(event.magnification)
        setHover(point)
    }
    override func mouseUp(with event:NSEvent) {
        dragging=false
        draggingSeparator=false
        setHover(convert(event.locationInWindow,from:nil))
    }
    func resetZoom() { zoom = .fit; pan = .zero; zoomChanged(zoom); needsLayout=true }
    func toggleZoom() {
        guard photoSize.width>0 else { return }
        switch zoom {
        case .fit: zoom = .actual
        case .actual:
            zoom = .double
            pan=CGPoint(x:pan.x*2,y:pan.y*2)
        case .double: resetZoom(); return
        }
        zoomChanged(zoom)
        needsLayout=true
    }
    override func mouseDown(with event:NSEvent) {
        guard photoSize.width>0 else { return }
        dragging=true
        if event.clickCount==2 { toggleZoom(); return }
        start=convert(event.locationInWindow,from:nil)
        draggingSeparator=mode==2 && (zoom == .fit || abs(start.x-line.frame.minX)<24)
        if draggingSeparator { mouseDragged(with:event) }
        else { setHover(nil) }
    }
    override func mouseDragged(with event:NSEvent) {
        guard dragging else { return }
        let p=convert(event.locationInWindow,from:nil)
        if draggingSeparator {
            hoverPoint=p
            let r=imageRect.intersection(bounds)
            split=min(0.94,max(0.06,(p.x-r.minX)/max(1,r.width)))
        } else {
            pan.x+=p.x-start.x; pan.y+=p.y-start.y
        }
        start=p
        needsLayout=true
    }
    private func rawFiles(_ sender:NSDraggingInfo) -> [URL] {
        let urls=sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],
            options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        return urls.filter(CameraRAW.accepts)
    }
    override func draggingEntered(_ sender:NSDraggingInfo) -> NSDragOperation {
        guard !rawFiles(sender).isEmpty else { return [] }
        setHover(nil)
        stroke(Palette.active,2)
        return .copy
    }
    override func draggingExited(_ sender:NSDraggingInfo?) { stroke(.clear,0) }
    override func performDragOperation(_ sender:NSDraggingInfo) -> Bool {
        stroke(.clear,0)
        let urls=rawFiles(sender)
        guard !urls.isEmpty else { return false }
        receive(urls)
        return true
    }
}

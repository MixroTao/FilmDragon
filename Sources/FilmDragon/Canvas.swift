import AppKit
import QuartzCore
#if SWIFT_PACKAGE
import FilmCore
#endif

final class Canvas: Surface {
    override var acceptsFirstResponder:Bool { true }
    var open: ()->Void = {}
    var receive: ([URL])->Void = { _ in }
    var zoomChanged: (Bool)->Void = { _ in }
    private let full=CALayer(), base=CALayer(), wipe=CALayer(), line=CALayer()
    private let grab=NSImageView()
    private lazy var importButton=Button(L("Click or drag files to import RAW"),"",.primary) { [weak self] in self?.open() }
    func sizeImportButton(large:Bool) {
        let font=NSFont.systemFont(ofSize:large ? 14:12,weight:.semibold)
        importButton.font=font
        let textWidth=importButton.title.size(withAttributes:[.font:font]).width
        importButton.setFrameSize(NSSize(width:ceil(textWidth)+44,height:large ? 38:32))
        needsLayout=true
    }
    private let hdrTag=label("HDR",11,.white,.bold,align:.center)
    private let sdrTag=label("SDR",11,.white,.bold,align:.center)
    private let placeholder=label("",13,Palette.dim,.medium,align:.center)
    private var photoSize=CGSize.zero
    private var split:CGFloat=0.5
    private var zoom:CGFloat=1
    private var pan=CGPoint.zero
    private var start=CGPoint.zero
    private var draggingSeparator=false
    private var imageRect=CGRect.zero
    var mode=0 { didSet { needsLayout=true } }
    var empty=true { didSet { importButton.isHidden = !empty; layer?.backgroundColor=(empty ? Palette.empty:Palette.back).cgColor } }

    init() {
        super.init(color:Palette.empty)
        layer?.masksToBounds=true
        for layer in [base,full,wipe,line] { layer.actions=["contents":NSNull(),"bounds":NSNull(),"position":NSNull()] }
        layer?.addSublayer(base)
        layer?.addSublayer(full)
        // Image I/O provides the gain-map-specific display transform.
        // Core Animation adapts it as the screen changes. No manual scaling.
        full.contentsFormat = .RGBA16Float
        full.toneMapMode = .ifSupported
        if #available(macOS 26.0,*) { full.preferredDynamicRange = .high }
        else { full.wantsExtendedDynamicRangeContent=true }
        base.toneMapMode = .never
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
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder:NSCoder) { fatalError() }

    func clear(_ text:String="") {
        photoSize = .zero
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
        photoSize=CGSize(width:hdr.width,height:hdr.height)
        placeholder.stringValue=""
        CATransaction.commit()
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
        let scale=min((bounds.width-20)/photoSize.width,(bounds.height-16)/photoSize.height)*zoom
        let w=round(scale*photoSize.width), h=round(scale*photoSize.height)
        let dx=max(0,(w-bounds.width)/2), dy=max(0,(h-bounds.height)/2)
        pan.x=min(dx,max(-dx,pan.x)); pan.y=min(dy,max(-dy,pan.y))
        let r=CGRect(x:round(bounds.midX-w/2+pan.x),y:round(bounds.midY-h/2+pan.y),width:w,height:h)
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
    }
    func resetZoom() { zoom=1; pan = .zero; zoomChanged(false); needsLayout=true }
    func toggleZoom() {
        if zoom>1 { resetZoom() }
        else { zoom=2; zoomChanged(true); needsLayout=true }
    }
    override func mouseDown(with event:NSEvent) {
        guard photoSize.width>0 else { return }
        if event.clickCount==2 { toggleZoom(); return }
        start=convert(event.locationInWindow,from:nil)
        draggingSeparator=mode==2 && (zoom==1 || abs(start.x-line.frame.minX)<24)
        if draggingSeparator { mouseDragged(with:event) }
    }
    override func mouseDragged(with event:NSEvent) {
        let p=convert(event.locationInWindow,from:nil)
        if draggingSeparator {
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

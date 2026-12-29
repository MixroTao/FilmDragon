import AppKit
import UniformTypeIdentifiers
#if SWIFT_PACKAGE
import FilmCore
#endif

final class DragHeader:Surface {
    override var mouseDownCanMoveWindow:Bool { true }
    override func mouseDown(with event:NSEvent) { window?.performDrag(with:event) }
}

/// One static line whenever it fits. Alternate complete values only on overflow.
final class PhotoTitle:Surface {
    let text=label("",12.5,.white,.bold)
    private(set) var timer:Timer?
    private var pages=[NSAttributedString]()
    private var page=0
    private var source:URL?
    private var details=""
    private var available:CGFloat=0
    private var center:CGFloat=0

    init() {
        super.init()
        text.lineBreakMode = .byClipping
        addSubview(text)
    }
    required init?(coder:NSCoder) { fatalError() }
    deinit { timer?.invalidate() }

    func show(_ url:URL?,_ info:String) {
        guard source != url || details != info else { return }
        source=url
        details=info
        rebuild()
    }
    func fit(center:CGFloat) {
        self.center=center
        if available != bounds.width {
            available=bounds.width
            rebuild()
        } else {
            positionText()
        }
    }

    private func rebuild() {
        timer?.invalidate()
        timer=nil
        page=0
        pages=[]
        guard let source,available>8 else {
            text.stringValue=""
            text.toolTip=nil
            return
        }
        let name=source.lastPathComponent
        let full=[name,details].filter { !$0.isEmpty }.joined(separator:"  ·  ")
        text.toolTip=full
        text.setAccessibilityLabel(full)
        func styled(_ value:String,filename:Bool) -> NSAttributedString {
            let font=filename ? NSFont.systemFont(ofSize:12.5,weight:.bold):
                NSFont.monospacedDigitSystemFont(ofSize:11.5,weight:.regular)
            return NSAttributedString(string:value,attributes:[.font:font,.foregroundColor:filename ? NSColor.white:Palette.dim])
        }
        let line=NSMutableAttributedString(attributedString:styled(name,filename:true))
        if !details.isEmpty { line.append(styled("    "+details,filename:false)) }
        // Leave room for the horizontal insets of the unbordered AppKit field.
        let limit=available-8
        if ceil(line.size().width)<=limit {
            pages=[line]
        } else {
            // Split only if a value alone is wider than the entire space. Keep graphemes intact.
            for (value,isName) in [(name,true),(details,false)] where !value.isEmpty {
                var part=""
                for ch in value {
                    let next=part+String(ch)
                    if !part.isEmpty && ceil(styled(next,filename:isName).size().width)>limit {
                        pages.append(styled(part,filename:isName))
                        part=String(ch)
                    } else { part=next }
                }
                pages.append(styled(part,filename:isName))
            }
        }
        positionText()
        if pages.count>1 {
            let clock=Timer(fire:Date(timeIntervalSinceNow:5),interval:5,repeats:true) { [weak self] _ in
                guard let self,!self.pages.isEmpty else { return }
                self.page=(self.page+1)%self.pages.count
                self.positionText()
            }
            timer=clock
            RunLoop.main.add(clock,forMode:.common)
        }
    }
    private func positionText() {
        guard pages.indices.contains(page) else { return }
        let value=pages[page]
        text.attributedStringValue=value
        let width=ceil(value.size().width)+8
        let x=max(0,min(floor(center-width/2),available-width))
        text.frame=NSRect(x:x,y:bounds.midY-9,width:width,height:18)
    }
}

final class Workspace:Surface,NSUserInterfaceValidations {
    var arrange:()->Void={}
    var selectPhotos:()->Void={}
    override func selectAll(_ sender:Any?) { selectPhotos() }
    // Standard Edit menu actions reach this view only after a field editor has
    // had the opportunity to handle text copy and paste.
    weak var studio:Studio?
    @objc func copy(_ sender:Any?) { studio?.copyGrade() }
    @objc func paste(_ sender:Any?) { studio?.pasteGrade() }
    func validateUserInterfaceItem(_ item:NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return studio?.canCopyGrade == true }
        if item.action == #selector(paste(_:)) { return studio?.canPasteGrade == true }
        return true
    }
    override func layout() { super.layout(); arrange() }
}

final class StudioWindow:NSWindow {
    weak var canvas:Canvas?
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown, event.charactersIgnoringModifiers?.lowercased()=="z",
           event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
           !(firstResponder is NSTextView),attachedSheet==nil,let canvas,!canvas.empty {
            if !event.isARepeat { canvas.toggleLoupe() }
            return
        }
        super.sendEvent(event)
        // AppKit routes ordinary mouse movement to the first responder. Keep
        // the loupe following the pointer even when an inspector field has focus.
        guard event.type == .mouseMoved,isKeyWindow,let canvas else { return }
        let point=canvas.convert(event.locationInWindow,from:nil)
        canvas.setHover(canvas.bounds.contains(point) ? point:nil)
    }
}

final class Studio:NSObject,NSWindowDelegate {
    let window:StudioWindow
    let root=Workspace(color:Palette.back)
    let canvas=Canvas()
    let inspector=Inspector()
    let header=DragHeader(color:Palette.bar)
    let footer=Surface(color:Palette.bar)
    let status=Surface(color:Palette.back)
    let headerLine=Surface(color:Palette.line)
    let rule=Surface(color:Palette.line)
    let footerLine=Surface(color:Palette.line)
    let mark=NSImageView()
    let title=label("FilmDragon",13,Palette.text,.semibold)
    let caption=PhotoTitle()
    let screen=label("",10.5,Palette.dim,.medium,mono:true)
    let detail=label("",10.5,Palette.dim,.regular,mono:true,align:.right)
    private var previewStatus:(basic:String,pro:String)?
    let count=label("",11,Palette.dim,.medium,mono:true)
    let outputName=label("",11.5,Palette.text,.medium,mono:true,align:.right)
    let folderName=label("",10.5,Palette.dim,align:.right)
    let indicator=NSProgressIndicator()
    let progress=NSProgressIndicator()
    let loading=NSProgressIndicator()
    lazy var mode=NSSegmentedControl(labels:["HDR","SDR",L("Compare")],trackingMode:.selectOne,target:self,action:#selector(changeMode))
    lazy var exportButton=Button(L("Export"),"square.and.arrow.up",.primary) { [weak self] in self?.export() }
    lazy var zoomButton=Button("","plus.magnifyingglass",.plain) { [weak self] in self?.canvas.toggleZoom() }
    lazy var loupeButton=Button("","",.plain) { [weak self] in self?.canvas.toggleLoupe() }
    lazy var sync=Button(L("Apply to all"),"square.stack.3d.up",.plain) { [weak self] in self?.syncAll() }
    lazy var browse=Button("","folder",.raised) { [weak self] in self?.chooseFolder() }
    lazy var clearFolder=Button("","xmark.circle",.plain) { [weak self] in self?.folder=nil }
    lazy var reveal=Button("", "folder.badge.magnifyingglass",.plain) { [weak self] in self?.revealResults() }
    lazy var filmstrip=Filmstrip(plus:{ [weak self] in self?.choose() },minus:{ [weak self] in self?.remove() })
    let renderer:Renderer
    let worker=PreviewWorker()
    let thumbs=OperationQueue()
    var shots=[Shot]()
    var current=0
    private var anchor=0
    var selection=Set<Int>()
    private var copiedGrade:(develop:Develop,film:Film)?
    var canCopyGrade:Bool { selection.contains(current) && currentShot != nil }
    var canPasteGrade:Bool { copiedGrade != nil && !selection.isEmpty && batch==nil }
    var currentShot:Shot? { shots.indices.contains(current) ? shots[current]:nil }
    var defaults=Recipe()
    var recipe:Recipe { currentShot?.recipe(defaults.output) ?? defaults }
    var batch:Batch?
    var logText=""
    var results=[URL]()
    var folder:URL? { didSet { updateFolder() } }
    var pending:DispatchWorkItem?
    var ticket=0
    var screenTimer:Timer?
    var proofHeadroom:Float?
    var decodedHeadroom:Float?

    init(engine:Renderer) {
        renderer=engine
        defaults.output.delivery = .appleHEIC
        window=StudioWindow(contentRect:NSRect(x:0,y:0,width:1290,height:845),
                        styleMask:[.titled,.resizable,.closable,.miniaturizable,.fullSizeContentView],
                        backing:.buffered,defer:false)
        super.init()
        window.appearance=NSAppearance(named:.darkAqua)
        window.backgroundColor=Palette.back
        window.titlebarAppearsTransparent=true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground=false
        window.canvas=canvas
        window.acceptsMouseMovedEvents=true
        window.title="FilmDragon"
        window.isReleasedWhenClosed=false
        window.delegate=self
        window.contentMinSize=NSSize(width:960,height:620)
        window.contentView=root
        if let available=NSScreen.main?.visibleFrame {
            window.setContentSize(.init(width:min(1390,max(1010,available.width*0.88)),
                                        height:min(960,max(660,available.height*0.91))))
        }
        window.center()
        window.initialFirstResponder=canvas
        thumbs.maxConcurrentOperationCount=2
        thumbs.qualityOfService = .utility
        configure()
        root.arrange={ [weak self] in self?.arrange() }
        arrange()
        updateFolder()
        refreshSelection()
        refreshScreen()
        screenTimer=Timer.scheduledTimer(withTimeInterval:2,repeats:true) { [weak self] _ in self?.refreshScreen() }
    }
    func configure() {
        root.studio=self
        for v in [header,status,footer,canvas,inspector,filmstrip,headerLine,footerLine,rule,loading] as [NSView] { root.addSubview(v) }
        for v in [mark,title,caption,mode,inspector.modes] as [NSView] { header.addSubview(v) }
        for v in [screen,detail,zoomButton,loupeButton] as [NSView] { status.addSubview(v) }
        for v in [count,outputName,folderName,browse,clearFolder,exportButton,indicator,progress,reveal,sync] as [NSView] {
            footer.addSubview(v)
        }
        mark.image=NSApp.applicationIconImage
        mark.imageScaling = .scaleProportionallyUpOrDown
        mode.segmentStyle = .rounded
        mode.selectedSegmentBezelColor=Palette.active
        mode.selectedSegment=0
        mode.controlSize = .small
        mode.font = .systemFont(ofSize:11.5,weight:.medium)
        mode.setAccessibilityLabel(L("Preview mode"))
        for i in 0...2 { mode.setWidth(i == 2 ? 78:49,forSegment:i) }
        outputName.setAccessibilityLabel(L("Output filename"))
        outputName.lineBreakMode = .byTruncatingMiddle
        outputName.isSelectable=true
        folderName.lineBreakMode = .byTruncatingMiddle
        folderName.setAccessibilityLabel(L("Save to"))
        folderName.isSelectable=true
        browse.toolTip=L("Choose output folder")
        reveal.toolTip=L("Show exports in Finder")
        clearFolder.toolTip=L("Next to original")
        zoomButton.toolTip=L("Zoom · Fit, 100%, 200%")
        zoomButton.setAccessibilityLabel(zoomButton.toolTip)
        zoomButton.font = .monospacedDigitSystemFont(ofSize:10.5,weight:.medium)
        loupeButton.image=loupeIcon()
        loupeButton.imagePosition = .imageOnly
        loupeButton.toolTip=L("Loupe (Z)")
        loupeButton.setAccessibilityLabel(loupeButton.toolTip)
        canvas.loupeChanged={ [weak self] enabled in
            self?.loupeButton.selected=enabled
            self?.loupeButton.setAccessibilityValue(enabled ? 1:0)
        }
        canvas.zoomChanged={ [weak self] zoom in
            guard let self else { return }
            self.zoomButton.image=symbol(zoom == .double ? "minus.magnifyingglass":"plus.magnifyingglass",12)
            self.zoomButton.title=zoom.title
            self.zoomButton.selected=zoom != .fit
            self.root.needsLayout=true
        }
        for wheel in [indicator,loading] {
            wheel.style = .spinning
            wheel.controlSize = .small
            wheel.isDisplayedWhenStopped=false
        }
        progress.isIndeterminate=false
        progress.style = .bar
        progress.isHidden=true
        canvas.open={ [weak self] in self?.choose() }
        canvas.receive={ [weak self] urls in self?.add(urls) }
        filmstrip.selected={ [weak self] index,flags in
            guard let self else { return }
            self.window.makeFirstResponder(self.canvas)
            self.select(index,flags)
        }
        root.selectPhotos={ [weak self] in
            guard let self, !self.shots.isEmpty else { return }
            self.selection=Set(self.shots.indices)
            self.refreshPicks()
        }
        inspector.changed={ [weak self] in self?.edit($0) }
        inspector.modeChanged={ [weak self] in
            self?.refreshScreen()
            self?.refreshStatus()
            self?.root.needsLayout=true
        }
        inspector.proofChanged={ [weak self] in self?.preview() }
        inspector.showNotes={ [weak self] in self?.notes() }
        let d=UserDefaults.standard
        if let path=d.string(forKey:"outputFolder"),FileManager.default.fileExists(atPath:path) {
            folder=URL(fileURLWithPath:path,isDirectory:true)
        }
    }
    func arrange() {
        let w=root.bounds.width,h=root.bounds.height
        let left=w-Inspector.width
        let top=arrangeHeader(width:w,fullscreen:window.styleMask.contains(.fullScreen))
        let bottom:CGFloat=46,strip:CGFloat=shots.isEmpty ? 0:68
        let readout:CGFloat=25
        func place(_ v:NSView,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat) {
            v.frame=NSRect(x:x,y:y,width:width,height:height)
        }
        place(inspector,left,top,Inspector.width,h-top-bottom)
        place(rule,left,top,1,h-top-bottom)
        place(footer,0,h-bottom,w,bottom)
        place(footerLine,0,h-bottom,w,1)
        place(canvas,0,top,left,h-top-bottom-strip-readout)
        place(loading,left-30,top+12,16,16)
        place(status,0,h-bottom-strip-readout,left,readout)
        place(screen,12,4,204,17)
        let zoomWidth:CGFloat=canvas.zoom == .fit ? 24:60
        place(loupeButton,left-31,0,24,24)
        place(zoomButton,loupeButton.frame.minX-1-zoomWidth,0,zoomWidth,24)
        let textStart:CGFloat=inspector.pro ? 220:12
        place(detail,textStart,4,zoomButton.frame.minX-textStart-5,17)
        filmstrip.isHidden=shots.isEmpty
        place(filmstrip,0,h-bottom-strip,left,strip)
        place(count,batch == nil ? 14:36,15,201,18)
        place(sync,223,9,120,27)
        place(indicator,13,15,16,16)
        place(progress,0,0,w,3)
        let nameX:CGFloat=shots.count>1 ? 350:244
        let nameWidth=max(0,w-316-nameX)
        place(outputName,nameX,6,nameWidth,18)
        place(folderName,nameX,outputName.stringValue.isEmpty ? 16:24,nameWidth,16)
        place(clearFolder,w-313,10,25,26)
        place(browse,w-283,10,30,26)
        place(reveal,w-248,10,30,26)
        place(exportButton,w-208,8,195,30)
    }
    @discardableResult func arrangeHeader(width w:CGFloat,fullscreen:Bool) -> CGFloat {
        // Window buttons belong to AppKit's title bar, outside the flipped content view.
        let zoom=window.standardWindowButton(.zoomButton)
        let buttons=zoom.map { root.convert($0.bounds,from:$0) } ?? .zero
        let visible = !fullscreen && buttons.midY>0 && buttons.midY<24
        let mid:CGFloat=visible ? buttons.midY:16
        let h=max(30,ceil(mid*2))
        let start:CGFloat=fullscreen ? 10:(visible ? buttons.maxX+15:86)
        header.frame=NSRect(x:0,y:0,width:w,height:h)
        headerLine.frame=NSRect(x:0,y:h-1,width:w,height:1)
        func center(_ v:NSView,_ x:CGFloat,_ width:CGFloat,_ height:CGFloat) {
            v.frame=NSRect(x:x,y:mid-height/2,width:width,height:height)
        }
        center(mark,start,23,23)
        center(title,start+27,85,18)
        center(inspector.modes,w-129,117,26)
        center(mode,inspector.modes.frame.minX-192,185,26)

        let leading=title.frame.maxX+10, trailing=mode.frame.minX-12
        center(caption,leading,max(0,trailing-leading),h)
        caption.fit(center:w/2-leading)
        return h
    }
    func windowDidEnterFullScreen(_ notification:Notification) { root.needsLayout=true }
    func windowDidExitFullScreen(_ notification:Notification) { root.needsLayout=true }
    func setPreviewStatus(_ recipe:Recipe,width:Int,height:Int) {
        let raw=recipe.develop.useOOTF ? "RAW · BT.2100 OOTF" : L("Linear RAW")
        let route=recipe.film.enabled ? Stock.catalog.first { $0.id==recipe.film.stockID }?.name ?? "" : raw
        let format=recipe.output.delivery.rawValue
        let size="    ·    \(width) × \(height)"
        previewStatus=(format+size,route+"    ·    "+format+"    ·    203 nit"+size)
        refreshStatus()
    }
    private func refreshStatus() {
        let value=inspector.pro ? previewStatus?.pro:previewStatus?.basic
        detail.stringValue=value ?? ""
        detail.toolTip=value
        zoomButton.isHidden=shots.isEmpty
        loupeButton.isHidden=shots.isEmpty
    }
    func refreshScreen() {
        screen.isHidden = !inspector.pro
        guard inspector.pro else {
            screen.stringValue=""
            screen.toolTip=nil
            return
        }
        let room=window.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
        if let content=proofHeadroom {
            screen.stringValue=fmt("Display %.2f× · File %.2f×",Double(room),Double(content))
        } else {
            screen.stringValue=room>1.005 ? fmt("Display EDR  %.2f×",Double(room)):L("SDR display · 1.00×")
        }
        screen.textColor=room>1.005 ? Palette.accent:Palette.dim
        screen.toolTip=L("HDR diffuse white · 203 nit")
        if let file=proofHeadroom, let decoded=decodedHeadroom, abs(file-decoded)>0.005 {
            screen.toolTip?.append("\n"+fmt("System preview headroom %.2f× · File headroom %.2f×",Double(decoded),Double(file)))
        }
    }
    func windowDidChangeScreen(_ notification:Notification) { refreshScreen() }
    func windowDidResignKey(_ notification:Notification) { canvas.endHover() }
    func windowDidBecomeKey(_ notification:Notification) {
        canvas.setHover(canvas.convert(window.mouseLocationOutsideOfEventStream,from:nil))
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if batch != nil { window.miniaturize(nil); return false }
        return true
    }
    @objc func changeMode() { canvas.mode=mode.selectedSegment }
    func setMode(_ i:Int) { mode.selectedSegment=i; changeMode() }
    func updateFolder() {
        folderName.stringValue=folder?.lastPathComponent ?? L("Next to original")
        folderName.toolTip=folder?.path ?? L("Next to original")
        clearFolder.isHidden=folder==nil
        refreshOutputName()
        UserDefaults.standard.set(folder?.path,forKey:"outputFolder")
    }
    func chooseFolder() {
        let dialog=NSOpenPanel()
        dialog.canChooseFiles=false; dialog.canChooseDirectories=true; dialog.canCreateDirectories=true
        dialog.prompt=L("Select folder")
        dialog.directoryURL=folder ?? currentShot?.url.deletingLastPathComponent()
        dialog.beginSheetModal(for:window) { [weak self] response in if response == .OK { self?.folder=dialog.url } }
    }
    func choose() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=CameraRAW.importTypes
        panel.allowsMultipleSelection=true
        panel.prompt=L("Import RAW")
        panel.beginSheetModal(for:window) { [weak self] response in
            if response == .OK { self?.add(panel.urls) }
        }
    }
    func add(_ urls:[URL]) {
        let valid=urls.map(\.standardizedFileURL).filter(CameraRAW.accepts)
        guard let first=valid.first else { alert(L("Select one or more RAW files.")); return }
        var existing=Set(shots.map(\.url))
        for url in valid where existing.insert(url).inserted {
            let shot=Shot(url,defaults)
            shots.append(shot)
            thumbs.addOperation { [weak self,weak shot] in
                autoreleasepool {
                    guard let s=CameraRAW.source(for:url) else { return }
                    let options:[CFString:Any]=[kCGImageSourceThumbnailMaxPixelSize:200,
                        kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceCreateThumbnailFromImageIfAbsent:true]
                    let thumb=CGImageSourceCreateThumbnailAtIndex(s,0,options as CFDictionary)
                    DispatchQueue.main.async {
                        guard let shot,shot.thumb==nil else { return }
                        shot.thumb=thumb; self?.filmstrip.refresh(shot)
                    }
                }
            }
        }
        current=shots.firstIndex { $0.url==first } ?? 0
        anchor=current
        selection=[current]
        refreshSelection()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }
    func select(_ index:Int,_ modifiers:NSEvent.ModifierFlags) {
        guard shots.indices.contains(index) else { return }
        let previous=current
        if modifiers.contains(.shift) {
            let range=Set(min(anchor,index)...max(anchor,index))
            selection=modifiers.contains(.command) ? selection.union(range):range
            current=index
        } else if modifiers.contains(.command) {
            if selection.remove(index) == nil {
                selection.insert(index)
                current=index
            } else if current==index {
                current=selection.min() ?? index
            }
            anchor=current
        } else {
            selection=[index]
            current=index
            anchor=index
        }
        if current==previous { refreshPicks() } else { refreshSelection() }
    }
    private func refreshPicks() {
        filmstrip.reload(shots,selection,focus:current)
        refreshOutputName()
        refreshCount()
        root.needsLayout=true
    }
    func remove(all:Bool=false) {
        guard batch==nil else { NSSound.beep(); return }
        guard all || !selection.isEmpty else { return }
        if all { shots=[]; thumbs.cancelAllOperations() }
        else { for i in selection.sorted(by:>) where shots.indices.contains(i) { shots.remove(at:i) } }
        current=max(0,min(shots.count-1,current))
        anchor=current
        selection=shots.isEmpty ? []:[current]
        worker.purge()
        refreshSelection()
    }
    func copyGrade() {
        guard canCopyGrade,let active=currentShot else { return }
        copiedGrade=(active.develop,active.film)
        if batch==nil { count.stringValue=L("Adjustments copied") }
    }
    func pasteGrade() {
        guard canPasteGrade,let copiedGrade else { return }
        apply(copiedGrade,to:selection)
    }
    func syncAll() {
        guard let active=currentShot else { return }
        apply((active.develop,active.film),to:shots.indices)
    }
    private func apply(_ grade:(develop:Develop,film:Film),to indices:some Collection<Int>) {
        let before=recipe
        for index in indices {
            let shot=shots[index]
            shot.develop=grade.develop
            shot.film=grade.film
            shot.result=nil
            shot.failed=false
        }
        refreshPicks()
        if recipe != before {
            inspector.display(recipe,currentShot?.info)
            preview()
        }
        count.stringValue=fmt("Applied to %d photos",indices.count)
    }
    func refreshSelection() {
        pending?.cancel()
        ticket+=1
        canvas.empty=shots.isEmpty
        proofHeadroom=nil
        refreshScreen()
        canvas.clear()
        loading.stopAnimation(nil)
        refreshPicks()
        inspector.display(recipe,currentShot?.info)
        mode.isEnabled = !shots.isEmpty
        sync.isHidden=shots.count<2 || batch != nil
        caption.show(currentShot?.url,currentShot?.info.map { $0.camera+"  ·  "+$0.dimensions } ?? "")
        previewStatus=nil
        refreshStatus()
        if currentShot != nil { preview() }
    }
    func refreshOutputName() {
        let value=exportJobs().first { $0.shot===currentShot }?.target.lastPathComponent ?? ""
        outputName.stringValue=value
        outputName.toolTip=value
    }
    func refreshCount() {
        guard batch==nil else { return }
        count.stringValue=shots.isEmpty ? "":fmt("%d of %d  ·  %d selected",current+1,shots.count,selection.count)
        exportButton.title=shots.isEmpty ? L("Export"):fmt("Export selected (%d)",selection.count)
        exportButton.isEnabled = !selection.isEmpty
        reveal.isHidden=results.isEmpty
    }
    func edit(_ r:Recipe) {
        var prior=recipe
        defaults.output=r.output
        if prior.output.overwrite != r.output.overwrite { refreshOutputName() }
        // Changes to the export queue have no effect on image data.
        prior.output.overwrite=r.output.overwrite
        prior.output.verbose=r.output.verbose
        prior.output.parallel=r.output.parallel
        guard prior != r else { return }
        if let shot=currentShot {
            shot.film=r.film; shot.develop=r.develop
            shot.result=nil
            filmstrip.refresh(shot)
            if prior.film.enabled != r.film.enabled || prior.film.stockID != r.film.stockID ||
                prior.output.delivery != r.output.delivery || prior.output.mono != r.output.mono {
                refreshOutputName()
            }
        } else { defaults=r; return }
        preview(debounce:true)
    }
    func preview(debounce:Bool=false) {
        guard let shot=currentShot else { return }
        pending?.cancel()
        ticket+=1
        let generation=ticket
        let r=recipe
        let task=DispatchWorkItem { [weak self,weak shot] in
            guard let self,let shot,self.ticket==generation else { return }
            self.loading.startAnimation(nil)
            self.worker.request(shot.url,recipe:r,engine:self.renderer,proof:self.inspector.proofAtExportSize) { [weak self,weak shot] reply in
                guard let self,let shot,self.ticket==generation else { return }
                self.loading.stopAnimation(nil)
                switch reply {
                case .success(let pic):
                    self.canvas.setImages(hdr:pic.hdr,sdr:pic.sdr)
                    self.proofHeadroom=pic.fileHeadroom
                    self.decodedHeadroom=pic.hdr.contentHeadroom
                    self.refreshScreen()
                    // The decoder owns baseline, as-shot WB, metering and lens support.
                    // Refresh those controls without rebuilding on each slider drag.
                    let refresh=shot.info==nil || shot.info?.decoders != pic.info.decoders ||
                        shot.info?.lensSupport != pic.info.lensSupport
                    shot.info=pic.info
                    if refresh { self.inspector.display(self.recipe,pic.info) }
                    self.inspector.stats(pic.stats)
                    self.caption.show(shot.url,pic.info.camera+"  ·  "+pic.info.dimensions)
                    self.setPreviewStatus(r,width:pic.hdr.width,height:pic.hdr.height)
                    shot.failed=false
                    if let reduced=thumbnail(pic.sdr) { shot.thumb=reduced }
                case .failure(let error):
                    self.proofHeadroom=nil
                    self.previewStatus=nil
                    self.refreshStatus()
                    self.refreshScreen()
                    self.canvas.clear(error.localizedDescription)
                    shot.failed=true
                }
                self.filmstrip.refresh(shot)
            }
        }
        pending=task
        DispatchQueue.main.asyncAfter(deadline:.now()+(debounce ? 0.075:0),execute:task)
    }
}

private func thumbnail(_ im:CGImage) -> CGImage? {
    let factor=min(1,200/Double(max(im.width,im.height)))
    let w=max(1,Int(Double(im.width)*factor)),h=max(1,Int(Double(im.height)*factor))
    let space=CGColorSpace(name:CGColorSpace.displayP3)!
    guard let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:space,
                          bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    c.interpolationQuality = .medium
    c.draw(im,in:CGRect(x:0,y:0,width:w,height:h))
    return c.makeImage()
}

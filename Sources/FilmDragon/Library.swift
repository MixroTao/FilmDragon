import AppKit
import ImageIO
#if SWIFT_PACKAGE
import FilmCore
#endif

final class Shot {
    let url:URL
    var info:CameraInfo?
    var develop:Develop
    var film:Film
    var thumb:CGImage?
    var result:URL?
    var failed=false
    init(_ url:URL,_ recipe:Recipe) {
        self.url=url; develop=recipe.develop; film=recipe.film
    }
    func recipe(_ output:Output) -> Recipe {
        var r=Recipe()
        r.develop=develop; r.film=film; r.output=output
        return r
    }
}

final class Thumb:Surface {
    weak var shot:Shot?
    let picture=NSImageView()
    let status=NSImageView()
    let pick=NSButton()
    var choose:(NSEvent.ModifierFlags)->Void = { _ in }
    init(_ shot:Shot,selected:Bool) {
        self.shot=shot
        super.init(color:Palette.back,radius:4)
        stroke(selected ? Palette.accent:Palette.line,selected ? 1.5:1)
        put(picture,3,3,66,38)
        picture.imageScaling = .scaleProportionallyUpOrDown
        let name=put(label(shot.url.deletingPathExtension().lastPathComponent,9.5,
                           selected ? Palette.accent:Palette.dim,.medium,align:.center),3,42,66,13)
        name.lineBreakMode = .byTruncatingMiddle
        pick.title=""
        pick.isBordered=false
        pick.setButtonType(.toggle)
        pick.imagePosition = .imageOnly
        pick.image=symbol("circle",13)
        pick.alternateImage=symbol("checkmark.circle.fill",13)
        pick.state=selected ? .on:.off
        pick.wantsLayer=true
        pick.layer?.backgroundColor=NSColor.black.withAlphaComponent(0.64).cgColor
        pick.layer?.cornerRadius=8
        pick.contentTintColor = .white
        pick.target=self
        pick.action=#selector(togglePick)
        pick.toolTip=L("Select photo")
        pick.setAccessibilityLabel(L("Select photo")+" · "+shot.url.lastPathComponent)
        put(pick,3,3,16,16)
        put(status,54,4,14,14)
        toolTip=shot.url.lastPathComponent
        refresh()
    }
    required init?(coder:NSCoder) { fatalError() }
    func refresh() {
        guard let shot else { return }
        if let cg=shot.thumb { picture.image=NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height)) }
        else { picture.image=symbol("photo",16); picture.contentTintColor=Palette.dim }
        status.image=shot.failed ? symbol("exclamationmark.triangle.fill",13) : (shot.result == nil ? nil:symbol("square.and.arrow.up.fill",12))
        status.contentTintColor=shot.failed ? .systemOrange:Palette.accent
    }
    @objc private func togglePick() { choose(.command) }
    override func hitTest(_ point:NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        return pick.frame.contains(convert(point,from:superview)) ? pick:self
    }
    override func mouseDown(with event:NSEvent) { choose(event.modifierFlags) }
}
final class Filmstrip:Surface {
    private let scroll=NSScrollView()
    private let strip=Surface()
    private let add:Button
    private let remove:Button
    private let clear:Button
    var large=false {
        didSet {
            for (button,icon) in [(add,"plus"),(remove,"minus"),(clear,"trash")] {
                button.image=symbol(icon,large ? 14:12)
            }
            needsLayout=true
        }
    }
    private var cards=[Thumb]()
    var selected: (Int,NSEvent.ModifierFlags)->Void = { _,_ in }
    init(plus:@escaping()->Void,minus:@escaping()->Void,reset:@escaping()->Void) {
        add=Button("","plus",.raised,action:plus)
        remove=Button("","minus",.raised,action:minus)
        clear=Button("","trash",.plain,action:reset)
        super.init(color:Palette.bar)
        scroll.drawsBackground=false
        scroll.hasHorizontalScroller=true
        scroll.autohidesScrollers=true
        scroll.scrollerStyle = .overlay
        scroll.documentView=strip
        addSubview(scroll)
        addSubview(add); addSubview(remove); addSubview(clear)
        add.toolTip=L("Import RAW")
        remove.toolTip=L("Remove selected")
        clear.toolTip=L("Clear filmstrip")
    }
    required init?(coder:NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        let width:CGFloat=large ? 30:26
        add.frame=NSRect(x:large ? 8:10,y:large ? 4:7,width:width,height:large ? 28:24)
        remove.frame=NSRect(x:add.frame.minX,y:36,width:width,height:add.frame.height)
        scroll.frame=NSRect(x:47,y:5,width:max(0,bounds.width-88),height:60)
        clear.frame=NSRect(x:bounds.width-width-8,y:large ? 18:20,width:width,height:large ? 32:27)
    }
    func reload(_ shots:[Shot],_ selection:Set<Int>,focus:Int) {
        cards.forEach { $0.removeFromSuperview() }
        strip.frame=NSRect(x:0,y:0,width:max(1,shots.count)*78,height:58)
        cards=shots.enumerated().map { i,shot in
            let view=Thumb(shot,selected:selection.contains(i))
            view.choose={ [weak self] in self?.selected(i,$0) }
            return strip.put(view,CGFloat(i)*78,0,72,57)
        }
        if cards.indices.contains(focus) { strip.scrollToVisible(cards[focus].frame) }
    }
    func refresh(_ shot:Shot) { cards.first { $0.shot===shot }?.refresh() }
}

final class PreviewWorker {
    private let queue=OperationQueue()
    private var source: (url:URL, settings:Develop, maxEdge:Int?, pixels:RawFrame)?
    init() { queue.maxConcurrentOperationCount=1; queue.qualityOfService = .userInitiated }
    func purge() {
        queue.cancelAllOperations()
        queue.addOperation { [weak self] in self?.source=nil }
    }
    struct Preview {
        let hdr:CGImage
        let sdr:CGImage
        let fileHeadroom:Float
        let info:CameraInfo
        let stats: (histogram:[Int],peak:Float,extended:Float)
    }
    func request(_ url:URL, recipe r:Recipe, engine:Renderer, proof:Bool=true, completion:@escaping(Result<Preview,Error>)->Void) {
        queue.cancelAllOperations()
        let work=BlockOperation()
        work.addExecutionBlock { [weak work,weak self] in
            guard let self, let work, !work.isCancelled else { return }
            autoreleasepool {
                do {
                    var raw=r.develop
                    raw.ev=0
                    raw.highlightEV=0
                    raw.midGrayEV=0
                    raw.shadowEV=0
                    raw.useOOTF=false
                    raw.matchPreview=false
                    let pixels:RawFrame
                    let maxEdge:Int?=proof ? nil:2048
                    if let last=self.source, last.url==url, last.settings==raw, last.maxEdge==maxEdge {
                        pixels=last.pixels
                    } else {
                        // Only the optional fast preview reduces the RAW before film processing.
                        pixels=try engine.decode(url,develop:raw,maxEdge:maxEdge)
                        self.source=(url,raw,maxEdge,pixels)
                    }
                    guard let info=pixels.camera else { throw DragonError("Cannot read this image.") }
                    guard !work.isCancelled else { return }
                    var previewRecipe=r
                    if !proof { previewRecipe.output.longEdge=maxEdge }
                    let image=try engine.develop(pixels,recipe:previewRecipe)
                    guard !work.isCancelled else { return }
                    // Proof the selected carrier and quality, not the fully
                    // expanded linear master. This also previews mono gain.
                    let encoded=try engine.encode(image)
                    guard !work.isCancelled else { return }
                    let pair=try encoded.displayImages()
                    let preview=Preview(hdr:pair.hdr,sdr:pair.sdr,fileHeadroom:encoded.fileHeadroom,
                                        info:info,stats:image.statistics())
                    DispatchQueue.main.async { if !work.isCancelled { completion(.success(preview)) } }
                } catch { DispatchQueue.main.async { if !work.isCancelled { completion(.failure(error)) } } }
            }
        }
        queue.addOperation(work)
    }
}

struct Job {
    let shot:Shot
    let source:URL
    let recipe:Recipe
    private let folder:URL
    private var version=1
    var target:URL { folder.appendingPathComponent(recipe.exportName(for:source,copy:version)) }

    init(_ shot:Shot,folder:URL,output:Output,reserved:inout Set<String>) {
        self.shot=shot
        source=shot.url
        recipe=shot.recipe(output)
        self.folder=folder
        while true {
            let path=target.standardizedFileURL.path
            if recipe.output.overwrite || !FileManager.default.fileExists(atPath:path), reserved.insert(path.lowercased()).inserted { break }
            version+=1
        }
    }

    // Another writer can claim a name during rendering. Retry only a collision,
    // keeping the encoded bytes and reporting the name actually written.
    func write(_ image:Encoded) throws -> Job {
        var job=self
        while true {
            do {
                try image.write(to:job.target,overwrite:recipe.output.overwrite)
                return job
            } catch CocoaError.fileWriteFileExists {
                job.version+=1
            } catch POSIXError.EEXIST {
                job.version+=1
            }
        }
    }
}

/// Each operation receives an immutable recipe snapshot. Cancel skips jobs
/// that have not started and lets current encodes finish their atomic writes.
final class Batch {
    private let queue=OperationQueue()
    private let group=DispatchGroup()
    private(set) var cancelled=false
    var progress: (Job,Error?,String)->Void = { _,_,_ in }
    var finish: ()->Void = {}
    func start(_ jobs:[Job],engine:Renderer) {
        queue.maxConcurrentOperationCount=jobs.first?.recipe.output.parallel ?? 1
        queue.qualityOfService = .userInitiated
        for j in jobs {
            group.enter()
            let op=BlockOperation { [weak self] in
                guard let self else { return }
                autoreleasepool {
                    let clock=ProcessInfo.processInfo
                    let a=clock.systemUptime
                    do {
                        let img=try engine.render(j.source,recipe:j.recipe)
                        let b=clock.systemUptime
                        let jpeg=try engine.encode(img)
                        let written=try j.write(jpeg)
                        var message=fmt("%@  ·  %.2f s",written.target.lastPathComponent,clock.systemUptime-a)
                        message+="  ·  \(img.width) × \(img.height) px"
                        if j.recipe.output.verbose,let low=jpeg.minimumGain,let high=jpeg.maximumGain {
                            message+="\n"+fmt("Render %.2fs · Base %.2fs · Gain %.2fs · Pack %.2fs",b-a,
                                          jpeg.timings[0],jpeg.timings[1],jpeg.timings[2])
                            message+="\n"+fmt("Gain map %d × %d · %.2f to %.2f stops",jpeg.mapWidth,jpeg.mapHeight,
                                            low,high)
                        } else if j.recipe.output.verbose {
                            message+="\n"+fmt("Render %.2fs · Apple HDR %.2fs · Mono %d × %d",b-a,
                                             jpeg.timings[0],jpeg.mapWidth,jpeg.mapHeight)
                        }
                        let log=message
                        DispatchQueue.main.async { self.progress(written,nil,log) }
                    } catch {
                        DispatchQueue.main.async { self.progress(j,error,j.source.lastPathComponent+" — "+error.localizedDescription) }
                    }
                }
            }
            op.completionBlock={ [group] in group.leave() }
            queue.addOperation(op)
        }
        group.notify(queue:.main) { [weak self] in self?.finish() }
    }
    func cancel() { cancelled=true; queue.cancelAllOperations() }
}

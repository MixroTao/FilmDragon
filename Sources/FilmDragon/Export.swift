import AppKit
import UniformTypeIdentifiers
#if SWIFT_PACKAGE
import FilmCore
#endif

extension Studio {
    func alert(_ title:String, _ body:String="") {
        let dialog=NSAlert()
        dialog.messageText=title
        dialog.informativeText=body
        dialog.addButton(withTitle:L("OK"))
        dialog.beginSheetModal(for:window)
    }
    func notes() {
        let r=recipe
        let path:String
        if !r.film.enabled {
            path=r.develop.useOOTF
                ? L("One BT.2100 PQ OOTF converts scene light to display light. White stays at 203 nit.")
                : L("No film curve. Scene highlights pass through linearly.")
        }
        else if Stock.catalog.first(where:{$0.id==r.film.stockID})?.negative == false {
            path=L("Reversal film has its own density response. Light box brightness scales the scan linearly.")
        } else {
            let response = r.film.stockID==Stock.silverPush.id
                ? L("Silver Push uses one monochrome density curve with a steep midsection and a gradual shoulder.")
                : L("The negative has a toe and shoulder. ADX10 decoding estimates scene exposure.")
            path=response + " " +
            (r.film.fullACES ? fmt("ACES 2 then maps to a %d nit display once.",r.film.acesPeak):L("The ACES display curve is off."))
        }
        var body=[
            L("RAW · Global and local tone mapping, contrast boost and EDR enhancement are off. Exposure is a linear multiplier."),
            L("Film simulation")+" · "+path,
            L("HDR · Diffuse white is 203 nit. The preview decodes an in-memory export. macOS adapts its gain map to the display, without changing the file."),
            L("SDR · The selected curve is applied only to the base. It never feeds back into the HDR master."),
            L("Limits · Sensor saturation, film density limits, gamut clipping and the 10,000 nit PQ boundary can lose detail.")
        ]
        if r.film.enabled {
            body.insert(L("Film bypasses the RAW OOTF. Halation redistributes exposure before development. Grain changes dye density before scanning. Highlight boost is off."),at:2)
        }
        alert(L("Tone mapping details"),body.joined(separator:"\n\n"))
    }
    func showLog() {
        showReport(L("Export log"),logText.isEmpty ? L("No export jobs yet."):logText,reveal:true)
    }
    func checkHDR() {
        let panel=NSOpenPanel()
        panel.title=L("Check HDR files")
        panel.message=L("Select the original and any copies to compare their gain maps and decoded brightness.")
        panel.allowedContentTypes=[.jpeg,.heic,.heif]
        panel.allowsMultipleSelection=true
        panel.beginSheetModal(for:window) { [weak self] response in
            guard let self,response == .OK else { return }
            let urls=panel.urls, engine=self.renderer
            DispatchQueue.global(qos:.userInitiated).async {
                let lines=urls.map { url in
                    autoreleasepool { () -> String in
                        do {
                            let d=try engine.inspectHDR(url)
                            var result="\(url.lastPathComponent)  ·  \(d.width) × \(d.height)\n"
                            if d.iso || d.legacy {
                                let kind=d.iso ? "ISO 21496-1":"Apple HDR"
                                let channels=d.mono ? L("Mono · Luminance"):L("RGB · Color")
                                result+="\(kind)  ·  \(channels)  ·  \(d.mapWidth) × \(d.mapHeight)\n"
                            } else { result+=L("No gain map detected by Image I/O.")+"\n" }
                            result+=fmt("Headroom %.2f× · Decoded peak %.2f×",d.headroom,d.peak)
                            return result
                        } catch { return url.lastPathComponent+"  ·  "+error.localizedDescription }
                    }
                }
                DispatchQueue.main.async { [weak self] in
                    let note=L("A decoded peak above 1× indicates pixels above reference white. A shared copy may differ from the in-app preview.")
                    self?.showReport(L("Check HDR files"),lines.joined(separator:"\n\n")+"\n\n"+note,reveal:false)
                }
            }
        }
    }
    private func showReport(_ title:String,_ text:String,reveal:Bool) {
        let dialog=NSAlert()
        dialog.messageText=title
        let scroller=NSScrollView(frame:NSRect(x:0,y:0,width:520,height:280))
        let field=NSTextView(frame:scroller.bounds)
        field.isEditable=false
        field.font = .monospacedSystemFont(ofSize:11,weight:.regular)
        field.textContainerInset=NSSize(width:9,height:8)
        field.string=text
        field.isVerticallyResizable=true
        field.autoresizingMask=[.width]
        scroller.hasVerticalScroller=true
        scroller.documentView=field
        dialog.accessoryView=scroller
        dialog.addButton(withTitle:L("Done"))
        if reveal && !results.isEmpty { dialog.addButton(withTitle:L("Show in Finder")) }
        dialog.beginSheetModal(for:window) { [weak self] response in
            if response == .alertSecondButtonReturn { self?.revealResults() }
        }
    }
    func revealResults() {
        if !results.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(results) }
    }
    /// Both the footer and the batch writer must account for identical
    /// camera filenames imported from different directories.
    func exportJobs(currentOnly:Bool=false) -> [Job] {
        guard let shot=currentShot else { return [] }
        let selected = currentOnly ? [shot] : (selection.count>1 ? selection.sorted().map { shots[$0] }:shots)
        var names=Set<String>()
        return selected.map { photo -> Job in
            let folder=self.folder ?? photo.url.deletingLastPathComponent()
            let settings=photo.recipe(defaults.output)
            var version=1
            var name=settings.exportName(for:photo.url)
            while !names.insert(folder.appendingPathComponent(name).standardizedFileURL.path.lowercased()).inserted {
                version+=1
                name=settings.exportName(for:photo.url,copy:version)
            }
            return Job(shot:photo,source:photo.url,target:folder.appendingPathComponent(name),recipe:settings)
        }
    }
    func export(currentOnly:Bool=false) {
        if let batch {
            batch.cancel()
            exportButton.isEnabled=false
            exportButton.title=L("Finishing…")
            return
        }
        guard currentShot != nil else { return }
        window.makeFirstResponder(nil)
        let jobs=exportJobs(currentOnly:currentOnly)
        let work=Batch()
        batch=work
        results=[]
        logText=""
        var completed=0,errors=0
        exportButton.image=symbol("stop.fill",12)
        exportButton.title=L("Cancel export")
        sync.isHidden=true
        reveal.isHidden=true
        indicator.startAnimation(nil)
        progress.isHidden=false
        progress.maxValue=Double(jobs.count)
        progress.doubleValue=0
        root.needsLayout=true
        count.stringValue=fmt("Exporting %d / %d",0,jobs.count)
        work.progress={ [weak self] j,error,line in
            guard let self else { return }
            completed+=1
            if error==nil {
                self.results.append(j.target)
                j.shot.result=j.target
            } else { errors+=1; j.shot.failed=true }
            self.logText+=line+"\n"
            self.progress.doubleValue=Double(completed)
            self.count.stringValue=fmt("Exporting %d / %d",completed,jobs.count)
            self.filmstrip.refresh(j.shot)
        }
        work.finish={ [weak self] in
            guard let self else { return }
            let cancelled=self.batch?.cancelled ?? false
            self.batch=nil
            self.exportButton.image=symbol("square.and.arrow.up")
            self.progress.isHidden=true
            self.indicator.stopAnimation(nil)
            self.sync.isHidden=self.shots.count<2
            self.root.needsLayout=true
            self.refreshCount()
            self.count.stringValue=cancelled ? fmt("Stopped · %d exported",self.results.count):
                fmt("%d exported · %d skipped",self.results.count,errors)
            if errors>0 || self.defaults.output.verbose { self.showLog() }
        }
        for j in jobs { j.shot.failed=false; j.shot.result=nil }
        work.start(jobs,engine:renderer)
    }
}

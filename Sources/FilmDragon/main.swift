import AppKit
#if SWIFT_PACKAGE
import FilmCore
#endif

final class Application:NSObject,NSApplicationDelegate {
    var studio:Studio?
    private var startup=[URL]()
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.appearance=NSAppearance(named:.darkAqua)
        menu()
        do {
            let editor=try Studio(engine:Renderer())
            studio=editor
            editor.window.makeKeyAndOrderFront(nil)
            let args=CommandLine.arguments.dropFirst().filter { $0.lowercased().hasSuffix(".dng") }.map { URL(fileURLWithPath:$0) }
            if !startup.isEmpty || !args.isEmpty { editor.add(startup+args) }
            NSApp.activate(ignoringOtherApps:true)
        } catch {
            let failure=NSAlert(error:error)
            failure.runModal()
            NSApp.terminate(nil)
        }
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        if let studio { studio.add(urls) } else { startup+=urls }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        studio?.window.makeKeyAndOrderFront(nil)
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if studio?.batch != nil {
            studio?.window.makeKeyAndOrderFront(nil)
            studio?.alert(L("Export in progress"),L("Finish the export or cancel it before quitting."))
            return .terminateCancel
        }
        return .terminateNow
    }
    func menu() {
        let bar=NSMenu()
        NSApp.mainMenu=bar
        func sub(_ title:String)->NSMenu {
            let menu=NSMenu(title:title)
            let item=NSMenuItem()
            item.submenu=menu
            bar.addItem(item)
            return menu
        }
        func entry(_ menu:NSMenu,_ name:String,_ key:String,_ action:Selector,_ modifiers:NSEvent.ModifierFlags = [.command]) {
            let item=menu.addItem(withTitle:name,action:action,keyEquivalent:key)
            item.keyEquivalentModifierMask=modifiers
            if responds(to:action) { item.target=self }
        }
        let app=sub("FilmDragon")
        entry(app,L("About FilmDragon"),"",#selector(about))
        app.addItem(.separator())
        entry(app,L("Hide FilmDragon"),"h",#selector(NSApplication.hide(_:)))
        entry(app,L("Quit FilmDragon"),"q",#selector(NSApplication.terminate(_:)))
        let file=sub(L("File"))
        entry(file,L("Import DNG")+"…","o",#selector(open))
        entry(file,L("Choose output folder")+"…","o",#selector(folder),[.command,.shift])
        entry(file,L("Remove selected"),"\u{8}",#selector(remove),[])
        entry(file,L("Clear filmstrip"),"\u{8}",#selector(clear),[.command,.shift])
        file.addItem(.separator())
        entry(file,L("Export HDR photos"),"e",#selector(export))
        entry(file,L("Export current photo"),"e",#selector(exportOne),[.command,.shift])
        entry(file,L("Export log"),"l",#selector(log))
        entry(file,L("Check HDR files")+"…","i",#selector(checkHDR),[.command,.shift])
        file.addItem(.separator())
        entry(file,L("Close"),"w",#selector(NSWindow.performClose(_:)))
        let edit=sub(L("Edit"))
        for (name,key,action) in [(L("Undo"),"z","undo:"),(L("Cut"),"x","cut:"),(L("Copy"),"c","copy:"),
                                  (L("Paste"),"v","paste:"),(L("Select all"),"a","selectAll:")] {
            entry(edit,name,key,NSSelectorFromString(action))
        }
        let view=sub(L("View"))
        entry(view,"HDR","1",#selector(hdr))
        entry(view,"SDR","2",#selector(sdr))
        entry(view,L("Compare"),"3",#selector(compare))
        entry(view,L("Zoom 2× or fit"),"0",#selector(zoom))
        entry(view,L("Previous photo"),"[",#selector(previous))
        entry(view,L("Next photo"),"]",#selector(next))
        let window=sub(L("Window"))
        entry(window,L("Minimize"),"m",#selector(NSWindow.performMiniaturize(_:)))
        entry(window,L("Full screen"),"f",#selector(NSWindow.toggleFullScreen(_:)),[.control,.command])
        NSApp.windowsMenu=window
        let help=sub(L("Help"))
        entry(help,L("Tone mapping details"),"",#selector(notes))
        entry(help,L("Data credits"),"",#selector(credits))
    }
    @objc func open() { studio?.choose() }
    @objc func folder() { studio?.chooseFolder() }
    @objc func remove() { if !(studio?.window.firstResponder is NSTextView) { studio?.remove() } }
    @objc func clear() { studio?.remove(all:true) }
    @objc func export() { if studio?.batch==nil { studio?.export() } }
    @objc func exportOne() { if studio?.batch==nil { studio?.export(currentOnly:true) } }
    @objc func log() { studio?.showLog() }
    @objc func checkHDR() { studio?.checkHDR() }
    @objc func hdr() { studio?.setMode(0) }
    @objc func sdr() { studio?.setMode(1) }
    @objc func compare() { studio?.setMode(2) }
    @objc func zoom() { studio?.canvas.toggleZoom() }
    @objc func next() { if let studio { studio.select(studio.current+1,[]) } }
    @objc func previous() { if let studio { studio.select(studio.current-1,[]) } }
    @objc func notes() { studio?.notes() }
    @objc func credits() { NSWorkspace.shared.open(Assets.directory) }
    @objc func about() {
        NSApp.orderFrontStandardAboutPanel(options:[.credits:NSAttributedString(
            string:"FilmDragon · GPL-3.0-only\nhttps://github.com/MixroTao/FilmDragon\n\n" +
                L("Film data adapted by FilmDragon from spektrafilm by Andrea Volpato.") +
                "\nhttps://github.com/andreavolpato/spektrafilm\nCC BY-SA 4.0\n\nACES 2 · OpenColorIO · Colour\nUltra HDR · OwenYou")])
    }
}
let application=NSApplication.shared
let delegate=Application()
application.setActivationPolicy(.regular)
application.delegate=delegate
application.run()

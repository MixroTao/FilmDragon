import XCTest
import AppKit
@testable import FilmCore
@testable import FilmDragon

@MainActor
final class InspectorTests: XCTestCase {
    private func views(_ view:NSView) -> [NSView] {
        [view]+view.subviews.flatMap { views($0) }
    }

    private func select(_ c:NSSegmentedControl,_ index:Int) {
        c.selectedSegment=index
        XCTAssertTrue(c.sendAction(c.action,to:c.target))
    }
    private func switches(_ inspector:Inspector,_ key:String) -> Switch? {
        views(inspector).compactMap { $0 as? Switch }.first { $0.accessibilityLabel()==L(key) }
    }
    private func flip(_ inspector:Inspector,_ key:String) throws {
        let c=try XCTUnwrap(switches(inspector,key))
        c.state=c.state == .on ? .off:.on
        XCTAssertTrue(c.sendAction(c.action,to:c.target))
    }

    func testProDecoderMenuFollowsTheCurrentOriginal() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var recipe=Recipe()
        recipe.develop.ev=0.3
        recipe.develop.tint=12
        panel.changed={ recipe=$0 }
        func popup() -> Popup? {
            views(panel).compactMap { $0 as? Popup }.first { $0.accessibilityLabel()==L("RAW decoder") }
        }
        func pick(_ name:String) throws {
            let menu=try XCTUnwrap(popup())
            menu.selectItem(withTitle:name)
            XCTAssertTrue(menu.sendAction(menu.action,to:menu.target))
        }
        var camera=CameraInfo(width:6000,height:4000,temperature:5500,tint:0,baseline:1.8,
                              camera:"Sigma FP2",recoverySupported:true)
        camera.decoders=RAWDecoderInfo(make:"Sigma",model:camera.camera,system:"8",
                                       supported:["8","8.dng","9.dng"],requested:nil)
        panel.display(recipe,camera)
        XCTAssertNil(popup())
        select(panel.modes,1)
        let automatic=fmt("Auto · %@","8.dng")
        XCTAssertEqual(popup()?.itemTitles,[automatic,"8","8.dng","9.dng"])
        XCTAssertEqual(popup()?.titleOfSelectedItem,automatic)
        try pick("8")
        XCTAssertEqual(recipe.develop.decoderVersion,"8")
        XCTAssertEqual(recipe.develop.ev,0.3)
        XCTAssertEqual(recipe.develop.tint,12)
        XCTAssertTrue(recipe.develop.recoverHighlights)
        select(panel.modes,0)
        XCTAssertNil(popup())
        select(panel.modes,1)
        XCTAssertEqual(popup()?.titleOfSelectedItem,"8")
        try pick(automatic)
        XCTAssertNil(recipe.develop.decoderVersion)
        try pick("8.dng")
        camera.decoders=RAWDecoderInfo(make:"Canon",model:"EOS",system:"8",
                                       supported:["7","8"],requested:recipe.develop.decoderVersion)
        panel.display(recipe,camera)
        XCTAssertEqual(popup()?.itemTitles,[fmt("Auto · %@","8"),"7","8"])
        XCTAssertEqual(popup()?.indexOfSelectedItem,0)
    }

    func testCR3PeripheralMatchIsIndependentOfExposureAndWarp() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var recipe=Recipe()
        panel.changed={ recipe=$0 }
        let field=CanonLensMetadata.Curve(points:[[0,1],[4300,0.25]])
        let geo=CanonLensMetadata.Curve(points:[[0,1],[4300,0.95]])
        let lens=LensProfile(name:"Test lens",distortion:nil,shading:nil,managedShading:true,
                             embeddedWarp:.init(geo,halfDiagonal:3786,shortSide:2100),
                             peripheralLight:.init(field,crop:1),lightReduction:0.5)
        var camera=CameraInfo(width:6000,height:4000,temperature:5500,tint:0,baseline:0,
                              camera:"Test",recoverySupported:true)
        camera.lensProfile=lens
        camera.lensSupport=lens.support
        XCTAssertEqual(camera.lensSource,"CR3")
        panel.display(recipe,camera)
        XCTAssertNil(switches(panel,"Match peripheral brightness"))
        select(panel.modes,1)
        XCTAssertNil(switches(panel,"Vignetting correction"))
        try flip(panel,"Match peripheral brightness")
        XCTAssertFalse(recipe.develop.correctVignetting)
        XCTAssertTrue(recipe.develop.correctDistortion)
        XCTAssertTrue(recipe.develop.matchPreview)
        camera.lensProfile?.lightReduction=nil
        camera.lensSupport=try XCTUnwrap(camera.lensProfile?.support)
        panel.display(recipe,camera)
        XCTAssertNil(switches(panel,"Match peripheral brightness"))
        XCTAssertEqual(switches(panel,"Vignetting correction")?.isEnabled,false)
    }

    func testLensControlsFollowTheCurrentOriginal() async throws {
        _=NSApplication.shared
        let inspector=Inspector()
        var recipe=Recipe()
        inspector.changed={ recipe=$0 }
        var camera=CameraInfo(width:6000,height:4000,temperature:5500,tint:0,baseline:0,
                              camera:"Test",recoverySupported:true)
        inspector.display(recipe,camera)
        XCTAssertNil(switches(inspector,"Lens correction"))
        camera.lensSupport = .profile(name:"Test lens",distortion:true,shading:true)
        inspector.display(recipe,camera)
        XCTAssertEqual(switches(inspector,"Lens correction")?.state,.on)
        XCTAssertNil(switches(inspector,"Distortion correction"))
        try flip(inspector,"Lens correction")
        XCTAssertFalse(recipe.develop.lensCorrection)
        select(inspector.modes,1)
        XCTAssertEqual(switches(inspector,"Vignetting correction")?.isEnabled,false)
        try flip(inspector,"Lens correction")
        try flip(inspector,"Vignetting correction")
        XCTAssertTrue(recipe.develop.correctDistortion)
        XCTAssertFalse(recipe.develop.correctVignetting)
        try flip(inspector,"Lens correction")
        try flip(inspector,"Lens correction")
        XCTAssertFalse(recipe.develop.correctVignetting)
        try flip(inspector,"Distortion correction")
        XCTAssertEqual(switches(inspector,"Lens correction")?.state,.off)
        try flip(inspector,"Lens correction")
        XCTAssertTrue(recipe.develop.correctDistortion && recipe.develop.correctVignetting)
        camera.lensSupport = .profile(name:"Other",distortion:true,shading:false)
        inspector.display(recipe,camera)
        XCTAssertNotNil(switches(inspector,"Distortion correction"))
        XCTAssertNil(switches(inspector,"Vignetting correction"))
        camera.lensSupport = .profile(name:"Hybrid",distortion:true,shading:false,managedShading:true)
        inspector.display(recipe,camera)
        XCTAssertEqual(switches(inspector,"Distortion correction")?.isEnabled,true)
        XCTAssertEqual(switches(inspector,"Vignetting correction")?.isEnabled,false)
        XCTAssertEqual(switches(inspector,"Vignetting correction")?.state,.on)
        try flip(inspector,"Lens correction")
        XCTAssertEqual(switches(inspector,"Distortion correction")?.isEnabled,false)
        XCTAssertEqual(switches(inspector,"Vignetting correction")?.state,.on)
        try flip(inspector,"Lens correction")
        camera.lensSupport = .apple
        inspector.display(recipe,camera)
        XCTAssertNil(switches(inspector,"Distortion correction"))
        XCTAssertNil(switches(inspector,"Vignetting correction"))
        try flip(inspector,"Lens correction")
        XCTAssertFalse(recipe.develop.lensCorrection)
        camera.lensSupport = .unavailable
        inspector.display(recipe,camera)
        XCTAssertEqual(switches(inspector,"Lens correction")?.isEnabled,false)
        XCTAssertEqual(switches(inspector,"Lens correction")?.state,.off)
        camera.lensSupport = .managed
        inspector.display(recipe,camera)
        XCTAssertEqual(switches(inspector,"Lens correction")?.isEnabled,false)
        XCTAssertEqual(switches(inspector,"Lens correction")?.state,.on)
        select(inspector.modes,0)
        XCTAssertNil(switches(inspector,"Lens correction"))
    }

    func testPreviewExposure() async throws {
        _=NSApplication.shared
        let inspector=Inspector()
        var recipe=Recipe()
        inspector.changed={ recipe=$0 }
        var camera=CameraInfo(width:6000,height:4000,temperature:5500,tint:0,baseline:1.75,
                              previewEV:1.24,camera:"Test",recoverySupported:true)
        inspector.display(recipe,camera)
        XCTAssertEqual(inspector.modes.selectedSegment,0)
        XCTAssertNil(switches(inspector,"Match preview exposure"))
        XCTAssertTrue(recipe.develop.useBaseline && recipe.develop.matchPreview && recipe.develop.recoverHighlights)
        select(inspector.modes,1)
        for ev in ["+1.75 EV","+1.24 EV"] {
            XCTAssertTrue(views(inspector).contains { ($0 as? NSTextField)?.stringValue==ev })
        }
        try flip(inspector,"Match preview exposure")
        XCTAssertTrue(recipe.develop.useBaseline)
        XCTAssertFalse(recipe.develop.matchPreview)
        try flip(inspector,"Camera baseline")
        XCTAssertFalse(recipe.develop.useBaseline)
        try flip(inspector,"Highlight recovery")
        try flip(inspector,"Display contrast · OOTF")
        XCTAssertFalse(recipe.develop.recoverHighlights || recipe.develop.useOOTF)
        XCTAssertEqual(recipe.develop.ev,0)
        camera.previewEV=nil
        inspector.display(recipe,camera)
        XCTAssertEqual(switches(inspector,"Match preview exposure")?.isEnabled,false)
        let original=recipe
        select(inspector.modes,0)
        XCTAssertEqual(recipe,original)
    }

    func testFilmMenuGroupsSeriesByBrandAndSelectsAcrossDividers() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var recipe=Recipe()
        recipe.film.enabled=true
        panel.display(recipe,nil)
        panel.changed={ recipe=$0 }
        func menu() throws -> Popup {
            try XCTUnwrap(views(panel).compactMap { $0 as? Popup }.first { $0.accessibilityLabel()==L("Film stock") })
        }
        // A nil entry is a native divider. No separators within a brand.
        let expected:[String?]=[
            "fujifilm_provia_100f","fujifilm_velvia_100","fujifilm_c200","fujifilm_pro_400h","fujifilm_xtra_400",
            nil,
            "kodak_vision3_50d","kodak_vision3_200t","kodak_vision3_250d","kodak_vision3_500t",
            "kodak_kodachrome_64","kodak_ektachrome_100","kodak_ektar_100",
            "kodak_portra_160","kodak_portra_400","kodak_portra_800","kodak_portra_800_push1","kodak_portra_800_push2",
            "kodak_gold_200","kodak_verita_200d","kodak_ultramax_400",
            nil,
            Stock.silverPush.id
        ]
        XCTAssertEqual(expected.compactMap { $0 }.count,Stock.catalog.count)
        XCTAssertEqual(try menu().selectedItem?.title.contains("250D"),true)
        for mode in [0,1] {
            select(panel.modes,mode)
            let items=try menu().itemArray
            XCTAssertEqual(items.count,expected.count)
            for (i,pair) in zip(items,expected).enumerated() {
                let (item,id)=pair
                guard let id else {
                    XCTAssertTrue(item.isSeparatorItem)
                    continue
                }
                let stock=try XCTUnwrap(Stock.catalog.first { $0.id==id })
                XCTAssertTrue(item.title.hasPrefix(stock.name+"   ·"),item.title)
                let popup=try menu()
                popup.selectItem(at:i)
                XCTAssertTrue(popup.sendAction(popup.action,to:popup.target))
                XCTAssertEqual(recipe.film.stockID,id)
                XCTAssertEqual(try menu().indexOfSelectedItem,i)
            }
        }
    }

    func testBasicKeepsFilmControlsVisibleWhenDisabled() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var recipe=Recipe()
        recipe.film.stockID="fujifilm_provia_100f"
        recipe.film.texture.formatMM=FilmFormat.super16.rawValue
        let off=recipe
        panel.display(recipe,nil)
        panel.changed={ recipe=$0 }
        func textureNote() -> Bool {
            views(panel).contains { ($0 as? NSTextField)?.stringValue==L("Grain, halation, MTF") }
        }
        for enabled in [false,true,false] {
            if recipe.film.enabled != enabled { try flip(panel,"Film simulation") }
            let labels=views(panel).compactMap { $0 as? NSTextField }
            let heading=try XCTUnwrap(labels.first { $0.stringValue==L("Film texture") })
            let note=try XCTUnwrap(labels.first { $0.stringValue==L("Grain, halation, MTF") })
            XCTAssertEqual(heading.textColor,.white)
            XCTAssertEqual(heading.alphaValue,1)
            XCTAssertEqual(heading.font,NSFont.systemFont(ofSize:12.5,weight:.semibold))
            XCTAssertEqual(note.textColor,Palette.dim)
            XCTAssertGreaterThanOrEqual(heading.frame.width,heading.intrinsicContentSize.width)
            XCTAssertLessThan(heading.frame.maxX,note.frame.minX)
            XCTAssertEqual(switches(panel,"Film texture")?.controlSize,.small)
            XCTAssertEqual(switches(panel,"Film simulation")?.isEnabled,true)
            for key in ["Film stock","Film texture","Format","Light box"] {
                let controls=views(panel).compactMap { $0 as? NSControl }.filter { $0.accessibilityLabel()==L(key) }
                XCTAssertFalse(controls.isEmpty,key)
                XCTAssertTrue(controls.allSatisfy { $0.isEnabled==enabled },key)
            }
        }
        XCTAssertEqual(recipe,off)
        select(panel.modes,1)
        XCTAssertNil(switches(panel,"Film texture"))
        try flip(panel,"Film simulation")
        XCTAssertFalse(textureNote())
    }

    func testFormatAndProSettings() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var recipe=Recipe()
        recipe.film.enabled=true
        panel.display(recipe,nil)
        panel.changed={ recipe=$0 }
        func named(_ key:String) -> Bool {
            views(panel).contains { $0.accessibilityLabel()==L(key) }
        }
        let format=try XCTUnwrap(views(panel).compactMap { $0 as? Popup }.first { $0.accessibilityLabel()==L("Format") })
        XCTAssertEqual(panel.modes.label(forSegment:0),"Basic")
        XCTAssertEqual(format.itemTitles,["Super8mm","Super16mm","Super35mm","VistaVision","IMAX"])
        XCTAssertEqual(FilmFormat.allCases.map { $0.rawValue },[5.79,12.42,24.90,37.72,70.41])
        XCTAssertEqual(recipe.film.texture.formatMM,37.72)
        XCTAssertEqual(format.indexOfSelectedItem,3)
        for (i,value) in FilmFormat.allCases.enumerated() {
            format.selectItem(at:i)
            XCTAssertTrue(format.sendAction(format.action,to:format.target))
            XCTAssertEqual(recipe.film.texture.formatMM,value.rawValue)
        }
        XCTAssertTrue(named("SDR adaptation"))
        let keys=["Film MTF","Halation","Film grain","Reflection radius","Particle area","ADX10 output","ACES peak",
                  "Quantize ADX10 to 10 bits","Balance neutral gray","SDR white","HDR peak","SDR tone map",
                  "Pipeline","P3 gamut","Parallel jobs","Encoder path","Gain map divisor","Gain map gamma",
                  "Overwrite existing files","Detailed timing log","Preview at export resolution"]
        for k in keys { XCTAssertFalse(named(k),k) }
        try flip(panel,"Film texture")
        XCTAssertFalse(recipe.film.texture.enabled)
        let disabledFormat=try XCTUnwrap(views(panel).compactMap { $0 as? Popup }.first { $0.accessibilityLabel()==L("Format") })
        XCTAssertFalse(disabledFormat.isEnabled)
        try flip(panel,"Film texture")
        let previous=recipe
        select(panel.modes,1)
        XCTAssertEqual(recipe,previous)
        for k in keys { XCTAssertTrue(named(k),k) }
        try flip(panel,"Film MTF")
        XCTAssertTrue(named("Emulsion scatter"))
        try flip(panel,"Film grain")
        try flip(panel,"Overwrite existing files")
        XCTAssertTrue(recipe.output.overwrite)
        select(panel.modes,0)
        XCTAssertFalse(recipe.output.overwrite)
        XCTAssertFalse(recipe.film.texture.mtf || recipe.film.texture.grain)
        XCTAssertEqual(recipe.film.texture.formatMM,70.41)
    }

    func testSizeUsesConditionalCustomSlider() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var recipe=Recipe()
        panel.changed={ recipe=$0 }
        let picker=try XCTUnwrap(views(panel).compactMap { $0 as? NSSegmentedControl }.first)
        func hasEdge() -> Bool { views(panel).contains { $0.accessibilityLabel()==L("Long edge") } }
        XCTAssertEqual((0...4).compactMap { picker.label(forSegment:$0) },[L("Original"),"2K","3K","4K",L("Custom")])
        XCTAssertEqual(picker.selectedSegment,2)
        XCTAssertFalse(hasEdge())
        select(picker,4)
        XCTAssertTrue(hasEdge())
        let input=try XCTUnwrap(views(panel).compactMap { $0 as? NSTextField }.first { $0.accessibilityLabel()==L("Long edge") })
        input.stringValue="3072"
        input.delegate?.controlTextDidEndEditing?(Notification(name:NSControl.textDidEndEditingNotification,object:input))
        select(panel.modes,1)
        XCTAssertTrue(hasEdge())
        for (i,n) in ([nil,2048,3072,4096] as [Int?]).enumerated() {
            select(picker,i)
            XCTAssertFalse(hasEdge())
            XCTAssertEqual(recipe.output.longEdge,n)
        }
        select(picker,4)
        XCTAssertEqual(recipe.output.longEdge,3072)
    }

    func testResetOnlySDRAdaptation() async throws {
        _=NSApplication.shared
        let panel=Inspector()
        var expected=Recipe()
        expected.output.white=203
        expected.output.longEdge=2048
        expected.develop.shadowEV=0.7
        expected.film.enabled=true
        var recipe=expected
        panel.changed={ recipe=$0 }
        for mode in [0,1] {
            select(panel.modes,mode)
            recipe.output.adaptation=18.5
            panel.display(recipe,nil)
            let button=try XCTUnwrap(views(panel).compactMap { $0 as? Button }.first {
                $0.accessibilityLabel()==L("Reset SDR adaptation")
            })
            XCTAssertTrue(button.sendAction(button.action,to:button.target))
            XCTAssertEqual(recipe,expected)
            let entry=try XCTUnwrap(views(panel).compactMap { $0 as? NSTextField }.first {
                $0.accessibilityLabel()==L("SDR adaptation")
            })
            XCTAssertEqual(entry.stringValue,"9.00")
        }
    }

    func testAdaptationUsesAbsoluteLuminance() {
        let o=Output()
        XCTAssertEqual(o.adaptation,9)
        XCTAssertEqual(o.white,120)
        let value=BaseCurve(o).encoded(SIMD3<Float>(repeating:9/203)).x
        XCTAssertEqual(powf(value,2.2)*o.white,9,accuracy:0.001)
    }

    func testControlsAndFormatDefaults() async throws {
        _=NSApplication.shared
        let inspector=Inspector()
        var r=Recipe()
        r.film.enabled=true
        r.output.delivery = .appleJPEG
        r.output.quality=73
        inspector.changed={ r=$0 }
        inspector.display(r,nil)
        func select(_ format:Delivery) throws {
            let popup=try XCTUnwrap(views(inspector).compactMap { $0 as? Popup }
                .first { $0.accessibilityLabel()==L("File format") })
            popup.selectItem(withTitle:format.rawValue)
            XCTAssertTrue(popup.sendAction(popup.action,to:popup.target))
            XCTAssertEqual(r.output.delivery,format)
        }
        try select(.appleHEIC)
        let visible=Set(views(inspector).compactMap { $0.accessibilityLabel() })
            .union(views(inspector).compactMap { ($0 as? NSButton)?.title })
            .union(views(inspector).compactMap { ($0 as? NSTextField)?.stringValue })
        for name in ["ADX10 output","Balance neutral gray","Film MTF","Reflection radius","Particle area",
                     "HEIC quality","JPEG quality","HDR peak","SDR tone map","Advanced output","Parallel jobs"] {
            XCTAssertFalse(visible.contains(L(name)),name)
        }
        XCTAssertTrue(r.film.fullACES && r.film.neutralBalance && r.film.texture.mtf)
        XCTAssertEqual(r.output.quality,95)
        XCTAssertEqual(r.output.peak,1000)
        XCTAssertEqual(r.output.tone,.rcm)
        XCTAssertEqual(r.output.parallel,4)
        inspector.modes.selectedSegment=1
        XCTAssertTrue(inspector.modes.sendAction(inspector.modes.action,to:inspector.modes.target))
        let quality=try XCTUnwrap(views(inspector).compactMap { $0 as? NSTextField }.first { $0.accessibilityLabel()==L("HEIC quality") })
        quality.stringValue="89"
        quality.delegate?.controlTextDidEndEditing?(Notification(name:NSControl.textDidEndEditingNotification,object:quality))
        try select(.ultraJPEG)
        XCTAssertEqual(r.output.quality,73)
        try select(.appleHEIC)
        XCTAssertEqual(r.output.quality,89)
    }
}

import AppKit

func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey:key,value:key,table:"Localizable")
}
func fmt(_ key: String, _ args: CVarArg...) -> String {
    String(format:L(key),locale:Locale.current,arguments:args)
}
extension NSColor {
    convenience init(hex: Int, alpha: CGFloat=1) {
        self.init(srgbRed:CGFloat((hex>>16)&255)/255, green:CGFloat((hex>>8)&255)/255,
                  blue:CGFloat(hex&255)/255, alpha:alpha)
    }
}
enum Palette {
    static let back=NSColor(hex:0x151515)
    static let empty=NSColor(hex:0x181818)
    static let bar=NSColor(hex:0x1f1f1f)
    static let panel=NSColor(hex:0x252525)
    static let raised=NSColor(hex:0x363636)
    static let track=NSColor(hex:0x505050)
    static let field=NSColor(hex:0x191919)
    static let line=NSColor.white.withAlphaComponent(0.09)
    static let text=NSColor(hex:0xf0f0f0)
    static let dim=NSColor(hex:0xababab)
    static let quiet=NSColor(hex:0x979797)
    static let accent=NSColor(hex:0xc6a58e)
    static let active=NSColor(named:"FilmBase") ?? NSColor(hex:0x805d49)
}
class Surface: NSView {
    override var isFlipped: Bool { true }
    init(color: NSColor = .clear, radius: CGFloat=0) {
        super.init(frame:.zero)
        wantsLayer=true
        layer?.backgroundColor=color.cgColor
        layer?.cornerRadius=radius
        layer?.cornerCurve = .continuous
    }
    required init?(coder: NSCoder) { fatalError() }
    func stroke(_ c:NSColor, _ thickness:CGFloat=1) {
        layer?.borderWidth=thickness
        layer?.borderColor=c.cgColor
    }
    @discardableResult func put<T:NSView>(_ v:T,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) -> T {
        v.frame=NSRect(x:x,y:y,width:w,height:h)
        addSubview(v)
        return v
    }
}
func label(_ text: String,_ size:CGFloat=11.5,_ color:NSColor=Palette.text,_ weight:NSFont.Weight = .regular,
           mono:Bool=false, align:NSTextAlignment = .left) -> NSTextField {
    let l=NSTextField(labelWithString:text)
    l.font=mono ? .monospacedDigitSystemFont(ofSize:size,weight:weight) : .systemFont(ofSize:size,weight:weight)
    l.textColor=color
    l.alignment=align
    l.lineBreakMode = .byTruncatingTail
    l.maximumNumberOfLines=1
    return l
}
func symbol(_ name:String,_ size:CGFloat=14,_ weight:NSFont.Weight = .medium) -> NSImage? {
    NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(
        NSImage.SymbolConfiguration(pointSize:size,weight:weight))
}

func loupeIcon() -> NSImage {
    let image=NSImage(size:NSSize(width:12,height:12),flipped:false) { rect in
        NSColor.white.setStroke()
        for inset:CGFloat in [0.5,2.5] {
            let ring=NSBezierPath(ovalIn:rect.insetBy(dx:inset,dy:inset))
            ring.lineWidth=1
            ring.stroke()
        }
        return true
    }
    image.isTemplate=true
    return image
}

final class Button: NSButton {
    enum Style { case primary, raised, plain, subtle }
    private let handler: () -> Void
    private let style: Style
    private var hover=false
    private var tracking: NSTrackingArea?
    var selected=false { didSet { paint() } }
    override var isEnabled: Bool { didSet { paint() } }

    init(_ title:String="",_ icon:String="",_ style:Style = .raised, action:@escaping ()->Void) {
        self.style=style
        handler=action
        super.init(frame:.zero)
        isBordered=false
        bezelStyle = .regularSquare
        setButtonType(.momentaryChange)
        focusRingType = .none
        font = .systemFont(ofSize:style == .primary ? 12:11.5,weight:style == .primary ? .semibold:.medium)
        self.title=title
        if !icon.isEmpty { image=symbol(icon,12); imagePosition=title.isEmpty ? .imageOnly:.imageLeading }
        wantsLayer=true
        layer?.cornerRadius=5
        layer?.cornerCurve = .continuous
        target=self
        self.action=#selector(performAction)
        paint()
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func performAction() { handler() }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area=NSTrackingArea(rect:bounds,options:[.inVisibleRect,.activeInKeyWindow,.mouseEnteredAndExited],owner:self)
        tracking=area
        addTrackingArea(area)
    }
    override func mouseEntered(with event:NSEvent) { hover=true; paint() }
    override func mouseExited(with event:NSEvent) { hover=false; paint() }
    func paint() {
        let tone:NSColor
        switch style {
        case .primary: tone=Palette.active
        case .raised: tone=Palette.raised
        case .plain: tone = .clear
        case .subtle: tone=Palette.accent.withAlphaComponent(0.10)
        }
        let color = selected ? Palette.accent.withAlphaComponent(0.17):tone
        let tint = style == .primary ? NSColor.white : (style == .subtle || selected ? Palette.accent:Palette.text)
        let over=hover && isEnabled
        let base=over ? color.blended(withFraction:0.11,of:.white) ?? color:color
        layer?.backgroundColor=base.cgColor
        contentTintColor=tint
        alphaValue = isEnabled ? 1:0.45
        needsDisplay=true
    }
    override func draw(_ dirtyRect:NSRect) {
        let color=contentTintColor ?? Palette.text
        let attrs: [NSAttributedString.Key:Any]=[.foregroundColor:color,.font:font!]
        let sz=title.size(withAttributes:attrs)
        let im=image?.size ?? .zero
        let gap:CGFloat=im.width>0 && sz.width>0 ? 6:0
        let start=round((bounds.width-im.width-sz.width-gap)/2)
        if isHighlighted { NSColor.black.withAlphaComponent(0.12).setFill(); bounds.fill() }
        if let image {
            let r=NSRect(x:start,y:round((bounds.height-im.height)/2),width:im.width,height:im.height)
            let tinted=NSImage(size:im,flipped:false) { rect in
                image.draw(in:rect)
                color.setFill()
                rect.fill(using:.sourceAtop)
                return true
            }
            tinted.draw(in:r)
        }
        title.draw(at:NSPoint(x:start+im.width+gap,y:round((bounds.height-sz.height)/2)),withAttributes:attrs)
    }
}

final class Popup: NSPopUpButton {
    private let handler: (Int)->Void
    init(_ titles:[String], selected:Int, separators:IndexSet=[], action:@escaping (Int)->Void) {
        handler=action
        super.init(frame:.zero,pullsDown:false)
        controlSize = .small
        font = .systemFont(ofSize:11.5)
        // Keep callbacks indexed by choice, regardless of intervening menu dividers.
        for (i,title) in titles.enumerated() {
            if separators.contains(i) { menu?.addItem(.separator()) }
            addItem(withTitle:title)
            lastItem?.tag=i
            if i==selected { select(lastItem) }
        }
        target=self
        self.action=#selector(choose)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func choose() {
        guard let item=selectedItem,!item.isSeparatorItem else { return }
        handler(item.tag)
    }
}
final class Switch: NSSwitch {
    private let handler: (Bool)->Void
    init(_ value:Bool, action:@escaping (Bool)->Void) {
        handler=action
        super.init(frame:.zero)
        controlSize = .mini
        state=value ? .on:.off
        target=self
        self.action=#selector(toggleValue)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func toggleValue() { handler(state == .on) }
}

/// AppKit handles dragging, keyboard actions and accessibility. Only the
/// narrow rail and thumb are drawn here, including the white balance axes.
private final class AdjustmentCell: NSSliderCell {
    var ramp:NSGradient?
    override func drawBar(inside rect:NSRect, flipped:Bool) {
        let track=NSRect(x:rect.minX,y:rect.midY-1.5,width:rect.width,height:3)
        let bar=NSBezierPath(roundedRect:track,xRadius:1.5,yRadius:1.5)
        if let ramp {
            ramp.draw(in:bar,angle:0)
        } else {
            Palette.track.setFill()
            bar.fill()
            let origin=CGFloat((max(minValue,0)-minValue)/(maxValue-minValue))
            let x=track.minX+origin*track.width
            let thumb=knobRect(flipped:flipped).midX
            Palette.accent.setFill()
            NSBezierPath(roundedRect:NSRect(x:min(thumb,x),y:track.minY,width:abs(thumb-x),height:3),
                         xRadius:1.5,yRadius:1.5).fill()
        }
    }
    override func drawKnob(_ knobRect:NSRect) {
        let dot=NSRect(x:round(knobRect.midX)-5,y:round(knobRect.midY)-5,width:10,height:10)
        let path=NSBezierPath(ovalIn:dot)
        NSColor.black.withAlphaComponent(0.35).setStroke()
        path.lineWidth=2
        path.stroke()
        (isHighlighted ? Palette.accent:Palette.text).setFill()
        path.fill()
    }
}

final class Numeric: Surface, NSTextFieldDelegate {
    enum Axis { case normal, temperature, tint }
    private let slider=NSSlider()
    private let entry=NSTextField()
    private let digits:Int
    private let handler:(Float)->Void
    private let range:ClosedRange<Float>
    private let step:Float
    private let logarithmic: Bool
    private let openRange: Bool
    private let typedRange: ClosedRange<Float>
    private var value:Float
    var isEnabled:Bool=true {
        didSet {
            slider.isEnabled=isEnabled
            entry.isEnabled=isEnabled
            alphaValue=isEnabled ? 1:0.40
        }
    }
    init(width:CGFloat,name:String,value:Float,range:ClosedRange<Float>,digits:Int=0,step:Float=1,
         log:Bool=false,openRange:Bool=false,unit:String="",typedRange:ClosedRange<Float>?=nil,
         axis:Axis = .normal, labelWidth:CGFloat=104, large:Bool=false,
         action:@escaping (Float)->Void) {
        self.value=value
        self.range=range
        self.step=step
        self.digits=digits
        self.logarithmic=log
        self.openRange=openRange
        self.typedRange=typedRange ?? range
        self.handler=action
        super.init()
        frame.size=NSSize(width:width,height:23)
        if labelWidth>0 { put(label(name,large ? 12.5:11.5),0,3,labelWidth-1,18) }
        let box=Surface(color:Palette.field,radius:4)
        let boxWidth:CGFloat=openRange || large || unit=="mm" ? 78:68
        put(box,width-boxWidth,1,boxWidth,21).autoresizingMask = .minXMargin
        box.stroke(Palette.line)
        entry.font = .monospacedDigitSystemFont(ofSize:large ? 12:11,weight:.medium)
        entry.isBezeled=false
        entry.drawsBackground=false
        entry.textColor=Palette.text
        entry.alignment = .right
        entry.focusRingType = .none
        entry.delegate=self
        entry.setAccessibilityLabel(name)
        let u:CGFloat=unit.isEmpty ? 0:(unit=="µm²" ? 27:(unit=="mm" ? 24:20))
        box.put(entry,2,3,boxWidth-u-5,16)
        if !unit.isEmpty { box.put(label(unit,10,Palette.dim),boxWidth-u,4,u,15) }
        let cell=AdjustmentCell()
        switch axis {
        case .temperature: cell.ramp=NSGradient(colors:[NSColor(hex:0x8297b1),Palette.dim,NSColor(hex:0xc6a47b)])
        case .tint: cell.ramp=NSGradient(colors:[NSColor(hex:0x80a18f),Palette.dim,NSColor(hex:0xb387a6)])
        case .normal: break
        }
        slider.cell=cell
        slider.minValue=Double(log ? log2f(range.lowerBound):range.lowerBound)
        slider.maxValue=Double(log ? log2f(range.upperBound):range.upperBound)
        slider.controlSize = .small
        slider.isContinuous=true
        slider.trackFillColor=Palette.accent
        slider.target=self
        slider.action=#selector(slide)
        slider.setAccessibilityLabel(name)
        put(slider,labelWidth-2,1,width-boxWidth-labelWidth-5,21).autoresizingMask = .width
        set(value)
    }
    required init?(coder:NSCoder) { fatalError() }
    func set(_ v:Float) {
        value=v
        slider.floatValue=logarithmic ? log2f(v):v
        let fixed=String(format:"%.*f",digits,Double(v))
        // A typed fractional white point or a small gamma must remain visible.
        entry.stringValue=openRange && Float(fixed) != v ? String(v) : fixed
    }
    func showUnavailable() {
        slider.doubleValue=slider.minValue
        entry.stringValue="—"
    }
    @objc private func slide() {
        guard isEnabled else { return }
        let v=logarithmic ? exp2f(slider.floatValue):slider.floatValue
        let factor=powf(10,Float(digits))
        let rounded=((v / step).rounded()*step*factor).rounded()/factor
        let next=max(range.lowerBound,min(range.upperBound,rounded))
        if value != next { set(next); handler(next) }
    }
    func controlTextDidEndEditing(_ obj:Notification) {
        guard let f=Float(entry.stringValue.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")),f.isFinite,
              openRange ? (f>0 && f<=Float(1_000_000)):typedRange.contains(f) else {
            NSSound.beep()
            set(value)
            return
        }
        let next=digits==0 && !openRange ? f.rounded():f
        set(next)
        if isEnabled { handler(next) }
    }
}

final class Scope: Surface {
    var histogram:[Int]=[] { didSet { needsDisplay=true } }
    init() {
        super.init(color:Palette.back,radius:4)
        toolTip=L("Linear light  ·  1× = 203 nit")
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(L("Histogram"))
    }
    required init?(coder:NSCoder) { fatalError() }
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        // Frame.statistics() spans −10 through +6 stops, 9 bins per stop.
        let r=NSRect(x:6,y:5,width:bounds.width-12,height:bounds.height-21)
        let zero=r.minX+r.width*10/16
        NSColor.white.withAlphaComponent(0.035).setFill()
        NSRect(x:zero,y:r.minY,width:r.maxX-zero,height:r.height).fill()
        for j in 1...3 {
            NSColor.white.withAlphaComponent(0.055).setFill()
            NSRect(x:r.minX,y:round(r.minY+r.height*CGFloat(j)/3),width:r.width,height:1).fill()
        }
        for i in 0...8 {
            let x=round(r.minX+CGFloat(i)*r.width/8)
            (i == 5 ? Palette.accent.withAlphaComponent(0.78):Palette.line).setFill()
            NSRect(x:x,y:r.minY,width:1,height:r.height).fill()
            let ev=2*i-10
            let text=ev==0 ? "0" : (ev>0 ? "+\(ev)":"\(ev)")
            let style:[NSAttributedString.Key:Any]=[.font:NSFont.monospacedDigitSystemFont(ofSize:9,weight:.medium),
                                                    .foregroundColor:i==5 ? Palette.accent:Palette.quiet]
            let width=text.size(withAttributes:style).width
            text.draw(at:NSPoint(x:min(r.maxX-width,max(r.minX,x-round(width/2))),y:r.maxY+2),withAttributes:style)
        }
        let maximum=sqrt(CGFloat(histogram.max() ?? 0))
        if maximum>0 {
            let step=r.width/CGFloat(histogram.count)
            for (k,v) in histogram.enumerated() {
                let h=sqrt(CGFloat(v))/maximum*r.height
                (k>=90 ? Palette.accent:NSColor(hex:0xc8c8c8)).setFill()
                NSRect(x:r.minX+CGFloat(k)*step,y:r.maxY-h,width:step+0.1,height:h).fill()
            }
        }
    }
}

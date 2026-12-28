import UIKit

private final class ToolRow: UIView {
    var preferredHeight: CGFloat = 44
    var arrange: (CGFloat, CGFloat) -> Void = { _, _ in }
    override func layoutSubviews() { super.layoutSubviews(); arrange(bounds.width, bounds.height) }
}

/// Stays visible above the controls or next to the thumbnails as the phone turns.
final class ProofMeter: UIView {
    let scope = Scope()
    let info = textLabel("", 11, ink: Ink.dim, digits: true)
    var leadingClearance: CGFloat = 0 { didSet { if oldValue != leadingClearance { setNeedsLayout() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Ink.panel
        info.textAlignment = .right
        scope.backgroundColor = Ink.panel
        scope.isOpaque = true
        scope.contentMode = .redraw
        scope.accessibilityLabel = L("Histogram")
        scope.accessibilityIdentifier = "editor.histogram"
        scope.isAccessibilityElement = true
        addSubview(scope)
        addSubview(info)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pad: CGFloat = bounds.width < 330 ? 10 : 14
        let x = max(pad, leadingClearance)
        let width = max(0,bounds.width-x-pad)
        let tall = bounds.height >= 100
        info.frame = CGRect(x: x, y: bounds.height-18, width: width, height: 16)
        let y: CGFloat = tall ? 14 : 6
        scope.frame = CGRect(x: x, y: y, width: width, height: max(0,info.frame.minY-y-(tall ? 8 : 3)))
    }
}

final class Adjustments: UIView {
    weak var editor: PocketEditor?
    private let tabs = UISegmentedControl(items: [L("Adjust"), L("Film"), L("Output")])
    private let scroll = UIScrollView()
    private let save = actionButton(L("Export"), "square.and.arrow.up", visible: true)
    private var rows: [ToolRow] = []
    private let sizeReadout = textLabel("", 12, ink: Ink.dim, digits: true)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Ink.panel
        tabs.accessibilityIdentifier = "editor.tabs"
        save.accessibilityIdentifier = "editor.export"
        tabs.selectedSegmentIndex = 0
        tabs.selectedSegmentTintColor = Ink.brown
        tabs.addAction(UIAction { [weak self] _ in
            self?.scroll.contentOffset = .zero
            self?.rebuild()
        }, for: .valueChanged)
        save.backgroundColor = Ink.brown
        save.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        save.setImage(UIImage(systemName: "square.and.arrow.up",
                             withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)), for: .normal)
        save.showsMenuAsPrimaryAction = true
        save.accessibilityLabel = L("Export selected photos")
        scroll.alwaysBounceVertical = false
        scroll.delaysContentTouches = false
        scroll.accessibilityIdentifier = "editor.controls"
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.automaticallyAdjustsScrollIndicatorInsets = false
        [tabs, save, scroll].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    func update() {
        guard let editor else { return }
        let s = editor.session
        save.isEnabled = !s.selected.isEmpty
        save.setTitle("  \(L("Export")) \(s.selected.count)", for: .normal)
        save.menu = editor.exportMenu()
        if let camera = editor.camera {
            let size = s.output.dimensions(width: camera.width, height: camera.height)
            let sizeText = "\(size.width) × \(size.height)"
            sizeReadout.text = sizeText
            editor.meter.info.text = s.output.delivery.rawValue + "   ·   " + sizeText
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let pad: CGFloat = w < 330 ? 10 : 14
        let start = max(pad, editor?.layout?.leadingClearance ?? 0)
        let rowWidth = max(0,w-start-pad)
        let buttonWidth = min(104, w * 0.30)
        tabs.frame = CGRect(x: start, y: 8, width: max(0,rowWidth-buttonWidth-9), height: 35)
        save.frame = CGRect(x: w-buttonWidth-pad, y: tabs.frame.minY, width: buttonWidth, height: tabs.bounds.height)
        save.layer.cornerRadius = save.bounds.height / 2
        let top = tabs.frame.maxY + 6
        // Keep the scroll indicator at the panel edge, outside the switches.
        scroll.frame = CGRect(x: 0, y: top, width: w, height: max(0,bounds.height-top))
        // Fit the four standard film rows on the outer screen. Additional
        // reversal controls can still scroll without shrinking the sliders.
        let filmRow = max(38, floor((scroll.bounds.height-4)/4))
        var y: CGFloat = 0
        for row in rows {
            let height = tabs.selectedSegmentIndex == 1 ? min(row.preferredHeight, filmRow) : row.preferredHeight
            row.frame = CGRect(x: start, y: y, width: rowWidth, height: height)
            y += row.frame.height
        }
        scroll.contentSize = CGSize(width: scroll.bounds.width, height: y+4)
    }

    private func row(_ children: [UIView], height: CGFloat = 44, enabled: Bool = true,
                     _ layout: @escaping (CGFloat, CGFloat) -> Void) {
        let r = ToolRow()
        children.forEach(r.addSubview)
        r.isUserInteractionEnabled = enabled
        r.alpha = enabled ? 1 : 0.39
        r.preferredHeight = height
        r.arrange = layout
        rows.append(r)
        scroll.addSubview(r)
    }

    private func toggle(_ name: String, _ on: Bool, id: String, enabled: Bool = true, hint: String = "",
                        change: @escaping (inout Recipe, Bool) -> Void) {
        let label = textLabel(name, 15, weight: .semibold)
        let note = textLabel(hint, 11, ink: Ink.dim)
        let control = UISwitch()
        control.accessibilityIdentifier = id
        control.onTintColor = Ink.brown
        control.isOn = on
        control.isEnabled = enabled
        control.accessibilityLabel = name
        control.addAction(UIAction { [weak editor, weak control] _ in
            guard let control else { return }
            editor?.change { change(&$0, control.isOn) }
        }, for: .valueChanged)
        row([label, note, control]) { w,h in
            control.sizeToFit()
            let available = max(0, w-control.bounds.width-7)
            let lead = min(label.intrinsicContentSize.width+6, available)
            label.frame = CGRect(x: 0, y: 0, width: lead, height: h)
            note.frame = CGRect(x: lead, y: 0, width: available-lead, height: h)
            control.center = CGPoint(x: w-control.bounds.width/2, y: h/2)
        }
    }

    private func menu(_ name: String, _ options: [String], _ index: Int, enabled: Bool = true,
                      groups: [String] = [], change: @escaping (inout Recipe, Int) -> Void) {
        let title = textLabel(name)
        let button = actionButton(options[index], nil)
        button.accessibilityLabel = name.isEmpty ? L("Film stock") : name
        button.accessibilityValue = options[index]
        button.rounded()
        button.showsMenuAsPrimaryAction = true
        var items: [UIMenuElement] = []
        var section: [UIAction] = []
        for (i, value) in options.enumerated() {
            section.append(UIAction(title: value, state: i == index ? .on : .off) { [weak editor] _ in
                editor?.change { change(&$0, i) }
            })
            if groups.isEmpty || i == options.count-1 || groups[i] != groups[i+1] {
                if groups.isEmpty { items += section }
                else { items.append(UIMenu(options: .displayInline, children: section)) }
                section = []
            }
        }
        button.menu = UIMenu(children: items)
        let mark = UIImageView(image: UIImage(systemName: "chevron.up.chevron.down"))
        mark.tintColor = Ink.dim
        mark.contentMode = .scaleAspectFit
        button.addSubview(mark)
        row([title, button], height: 48, enabled: enabled) { w,h in
            let lead = name.isEmpty ? 0 : min(115, w*0.33)
            let height = min(40,h-4)
            title.frame = CGRect(x: 0, y: 0, width: lead, height: h)
            button.frame = CGRect(x: lead, y: (h-height)/2, width: w-lead, height: height)
            mark.frame = CGRect(x: w-lead-22, y: height/2-8, width: 12, height: 16)
        }
    }

    private func slider(_ name: String, _ value: Float, _ range: ClosedRange<Float>, _ step: Float,
                        _ decimals: Int = 0, _ unit: String = "", logarithmic: Bool = false,
                        enabled: Bool = true, reset: Float? = nil, edge: Bool = false,
                        change: @escaping (inout Recipe, Float) -> Void) {
        let label = textLabel(name, 14)
        let control = UISlider()
        control.minimumTrackTintColor = Ink.accent
        control.maximumTrackTintColor = UIColor(white: 0.3, alpha: 1)
        control.accessibilityLabel = name
        control.minimumValue = logarithmic ? log(range.lowerBound) : range.lowerBound
        control.maximumValue = logarithmic ? log(range.upperBound) : range.upperBound
        control.value = logarithmic ? log(value) : value
        let number = actionButton("", nil)
        number.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        number.contentHorizontalAlignment = .right
        number.tintColor = Ink.accent
        func formatted(_ f: Float) -> String { String(format: "%.*f", decimals, f) }
        func setNumber(_ v: Float) {
            let string = formatted(v) + (unit.isEmpty ? "" : " "+unit)
            number.setTitle(string, for: .normal)
            number.accessibilityLabel = name + " " + string
        }
        setNumber(value)
        let apply: (Float, Bool) -> Void = { [weak editor] v, rebuild in
            if edge { editor?.session.chooseSize(edge: Int(v), isCustom: true) }
            editor?.change(rebuild: rebuild) { change(&$0, v) }
        }
        control.addAction(UIAction { [weak control, weak number] _ in
            guard let f = control?.value else { return }
            let raw = logarithmic ? exp(f) : f
            let v = min(range.upperBound, max(range.lowerBound, (raw / step).rounded() * step))
            number?.setTitle(formatted(v) + (unit.isEmpty ? "" : " "+unit), for: .normal)
            apply(v, false)
        }, for: .valueChanged)
        number.addAction(UIAction { [weak editor, weak number] _ in
            let alert = UIAlertController(title: name, message: nil, preferredStyle: .alert)
            alert.addTextField {
                $0.keyboardType = range.lowerBound < 0 ? .numbersAndPunctuation : .decimalPad
                $0.text = number?.title(for: .normal)?.components(separatedBy: " ").first
                $0.clearButtonMode = .always
            }
            alert.addAction(UIAlertAction(title: L("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: L("Done"), style: .default) { [weak alert] _ in
                guard let text = alert?.textFields?.first?.text?.replacingOccurrences(of: ",", with: "."),
                      let v = Float(text), v.isFinite else { return }
                let allowed: ClosedRange<Float> = edge ? 1...65535 : range
                apply(min(allowed.upperBound, max(allowed.lowerBound, (v/step).rounded()*step)), true)
            })
            editor?.present(alert, animated: true)
        }, for: .touchUpInside)
        let undo = actionButton(L("Reset"), "arrow.counterclockwise") { if let reset { apply(reset, true) } }
        undo.isHidden = reset == nil
        row([label,control,number,undo], enabled: enabled) { w,h in
            let lead = min(reset == nil ? 94 : 108, w * 0.30)
            let end = w - (reset == nil ? 0 : 40)
            let readout: CGFloat = unit.isEmpty ? 56 : 70
            label.frame = CGRect(x: 0, y: 0, width: lead-4, height: h)
            control.frame = CGRect(x: lead, y: 0, width: max(0,end-lead-readout-6), height: h)
            number.frame = CGRect(x: end-readout, y: 0, width: readout, height: h)
            undo.frame = CGRect(x: end, y: 0, width: 40, height: h)
        }
    }

    func rebuild() {
        rows.forEach { $0.removeFromSuperview() }
        rows = []
        guard let editor else { return }
        let r = editor.session.recipe
        update()
        switch tabs.selectedSegmentIndex {
        case 0:
            let shot = actionButton(L("As shot"), nil) { [weak editor] in
                editor?.change { $0.develop.temperature = nil; $0.develop.tint = nil }
            }
            shot.tintColor = Ink.accent
            let reset = actionButton(L("Reset"), "arrow.counterclockwise") { [weak editor] in
                editor?.change { $0.develop = Develop() }
            }
            let title = textLabel(L("RAW adjustments"), 15, weight: .semibold)
            row([shot, reset, title], height: 38) { w, _ in
                title.frame = CGRect(x: 0, y: 0, width: w-135, height: 38)
                shot.frame = CGRect(x: w-130, y: 0, width: 85, height: 38)
                reset.frame = CGRect(x: w-40, y: 0, width: 40, height: 38)
            }
            let d = r.develop
            slider(L("Exposure"), d.ev, -6...6, 0.05, 2, "EV") { $0.develop.ev = $1 }
            slider(L("Temperature"), d.temperature ?? editor.camera?.temperature ?? 5500, 2000...50000, 10, 0, "K", logarithmic: true) { $0.develop.temperature = $1 }
            slider(L("Tint"), d.tint ?? editor.camera?.tint ?? 0, -150...150, 0.5, 1) { $0.develop.tint = $1 }
            slider(L("Highlights"), d.highlightEV, Develop.toneRange, 0.05, 2, "EV") { $0.develop.highlightEV = $1 }
            slider(L("Middle gray"), d.midGrayEV, Develop.toneRange, 0.05, 2, "EV") { $0.develop.midGrayEV = $1 }
            slider(L("Shadows"), d.shadowEV, Develop.toneRange, 0.05, 2, "EV") { $0.develop.shadowEV = $1 }
            if let support = editor.camera?.lensSupport, support != .unavailable {
                toggle(L("Lens correction"), d.lensCorrection, id: "raw.lens", hint: support == .apple ? "Apple" : "Lensfun") {
                    $0.develop.lensCorrection = $1
                }
            }
        case 1:
            let f = r.film, t = f.texture
            toggle(L("Film simulation"), f.enabled, id: "film.enabled") { $0.film.enabled = $1 }
            let list = Stock.menuOrder
            let names = list.map { $0.name + "  ·  " + ($0.monochrome ? L("High contrast B&W") : L($0.negative ? "Negative" : "Reversal")) }
            let index = list.firstIndex { $0.id == f.stockID } ?? 0
            menu("", names, index, enabled: f.enabled, groups: list.map(\.brand)) { $0.film.stockID = list[$1].id }
            if !list[index].negative {
                slider(L("Light box"), f.lightboxNits, 203...4000, 1, 0, "nit", enabled: f.enabled) { $0.film.lightboxNits = $1 }
            }
            toggle(L("Film texture"), t.enabled, id: "film.texture", enabled: f.enabled, hint: L("Grain, halation, MTF")) { $0.film.texture.enabled = $1 }
            let formats = FilmFormat.allCases
            menu(L("Format"), formats.map(\.title), formats.firstIndex { $0.rawValue == t.formatMM } ?? 0,
                 enabled: f.enabled && t.enabled) { $0.film.texture.formatMM = formats[$1].rawValue }
        default:
            let o = r.output, kinds = Delivery.allCases
            menu(L("File format"), kinds.map(\.rawValue), kinds.firstIndex(of: o.delivery) ?? 0) { $0.output.delivery = kinds[$1] }
            if o.delivery == .ultraJPEG {
                menu(L("Gain map"), [L("RGB · Color"), L("Mono · Luminance")], o.mono ? 1 : 0) { $0.output.mono = $1 == 1 }
            } else {
                let label = textLabel(L("Gain map")), value = textLabel(L("Mono · Display P3"), 13, ink: Ink.dim)
                value.textAlignment = .right
                row([label, value], height: 34) { w, _ in
                    label.frame = CGRect(x: 0, y: 0, width: w*0.4, height: 34)
                    value.frame = CGRect(x: w*0.4, y: 0, width: w*0.6, height: 34)
                }
            }
            let label = textLabel(L("Photo size")), size = sizeReadout
            size.textAlignment = .right
            let presets: [Int?] = [nil,2048,3072,4096,nil]
            let choices = UISegmentedControl(items: [L("Original"),"2K","3K","4K",L("Custom")])
            choices.selectedSegmentTintColor = Ink.brown
            choices.selectedSegmentIndex = editor.session.custom ? 4 : presets.firstIndex(of: o.longEdge) ?? 0
            choices.addAction(UIAction { [weak editor, weak choices] _ in
                guard let i = choices?.selectedSegmentIndex, presets.indices.contains(i) else { return }
                editor?.session.chooseSize(edge: presets[i], isCustom: i == 4)
                editor?.change { _ in }
            }, for: .valueChanged)
            row([label,size,choices], height: 72) { w, _ in
                label.frame = CGRect(x: 0, y: 0, width: w/2, height: 30)
                size.frame = CGRect(x: w/2, y: 0, width: w/2, height: 30)
                choices.frame = CGRect(x: 0, y: 31, width: w, height: 34)
            }
            if editor.session.custom {
                slider(L("Long edge"), Float(editor.session.customEdge), 256...8192, 1, 0, "px", logarithmic: true, edge: true) { _,_ in }
            }
            if o.delivery != .appleHEIC {
                slider(L("JPEG quality"), Float(o.quality), 0...100, 1) { $0.output.quality = Int($1) }
            }
            slider(L("SDR adaptation"), o.adaptation, 0.01...30, 0.01, 2, "nit", reset: Output().adaptation) { $0.output.adaptation = $1 }
            let file = textLabel(editor.outputName, 12, ink: Ink.dim)
            file.numberOfLines = 2
            row([file]) { w,h in file.frame = CGRect(x: 0, y: 0, width: w, height: h) }
        }
        setNeedsLayout()
    }
}

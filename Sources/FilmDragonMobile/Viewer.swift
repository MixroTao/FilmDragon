import UIKit

/// The normal view and the loupe share CGImages and the same wipe position.
/// Keep both layers mounted when crossing the boundary to avoid an SDR flash.
private final class PairView: UIView {
    private let hdr = CALayer(), sdr = CALayer(), maskLayer = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        hdr.contentsFormat = .RGBA16Float
        hdr.toneMapMode = .ifSupported
        if #available(iOS 26, *) { hdr.preferredDynamicRange = .high }
        else { hdr.wantsExtendedDynamicRangeContent = true }
        sdr.toneMapMode = .never
        maskLayer.backgroundColor = UIColor.white.cgColor
        layer.addSublayer(sdr)
        layer.addSublayer(hdr)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ proof: Proof?) {
        hdr.contents = proof?.hdr
        sdr.contents = proof?.sdr
    }

    func update(image: CGRect, mode: Int, split: CGFloat) {
        hdr.frame = image
        sdr.frame = image
        hdr.isHidden = mode == 1
        sdr.isHidden = mode == 0
        if mode == 2 {
            maskLayer.frame = CGRect(x: 0, y: 0, width: max(0, split-image.minX), height: image.height)
            if hdr.mask == nil { hdr.mask = maskLayer }
        } else { hdr.mask = nil }
    }
}

final class Scope: UIView {
    var bins: [Int] = [] { didSet { setNeedsDisplay() } }

    override func draw(_ rect: CGRect) {
        guard !bins.isEmpty, let ctx = UIGraphicsGetCurrentContext() else { return }
        let step = bounds.width / CGFloat(bins.count)
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.15).cgColor)
        for stop in stride(from: 2, through: 14, by: 2) {
            ctx.fill(CGRect(x: CGFloat(stop * 9) * step, y: 0, width: 0.5, height: bounds.height))
        }
        let top = CGFloat(max(bins.max() ?? 0, 1))
        ctx.move(to: CGPoint(x: 0, y: bounds.maxY))
        for (i, val) in bins.enumerated() {
            ctx.addLine(to: CGPoint(x: CGFloat(i) * step, y: bounds.height * (1-sqrt(CGFloat(val)/top))))
        }
        ctx.addLine(to: CGPoint(x: bounds.width, y: bounds.height))
        ctx.setFillColor(Ink.dim.cgColor)
        ctx.fillPath()
        ctx.setFillColor(Ink.accent.cgColor)
        ctx.fill(CGRect(x: 90*step, y: 0, width: 1, height: bounds.height))
    }
}

final class Viewer: UIView, UIGestureRecognizerDelegate {
    var mode = 0 { didSet { setNeedsLayout() } }
    var loupe = false { didSet { setNeedsLayout() } }
    var stepPhoto: (Int) -> Void = { _ in }
    var zoomChanged: (String) -> Void = { _ in }
    private let photo = PairView(), lens = PairView()
    private let rim = UIVisualEffectView()
    private let power = textLabel("200%", 11, weight: .semibold, digits: true)
    private let caption = textLabel("", 11, ink: UIColor(white: 0.94, alpha: 1))
    var captionText: String? {
        get { caption.text }
        set { caption.text = newValue; setNeedsLayout() }
    }
    var showsCaption = true { didSet { if oldValue != showsCaption { setNeedsLayout() } } }
    private let line = UIView()
    private let left = textLabel("HDR", 11, weight: .bold), right = textLabel("SDR", 11, weight: .bold)
    private var ratio: CGFloat = 0.5
    private var sample = CGPoint(x: 0.5, y: 0.5)
    private var pan = CGPoint.zero
    private var imageSize = CGSize.zero
    private var diameter: CGFloat = 154, powerFactor: CGFloat = 2
    private var zoom: CGFloat = 0
    private var draggingDivider = false
    private var multiTouch = false
    private var touchStart = CGPoint.zero
    private var photoRect = CGRect.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Ink.ground
        clipsToBounds = true
        line.backgroundColor = .white
        power.accessibilityIdentifier = "viewer.lensPower"
        if #available(iOS 26, *) { rim.effect = UIGlassEffect(style: .clear) }
        else { rim.effect = UIBlurEffect(style: .systemThinMaterialDark) }
        for v in [rim, lens] {
            v.clipsToBounds = true
            v.layer.borderWidth = 0.8
            v.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        }
        lens.backgroundColor = Ink.ground
        for b in [left, right, power] {
            b.textAlignment = .center
            b.rounded(6, UIColor.black.withAlphaComponent(0.6))
        }
        accessibilityIdentifier = "viewer.canvas"
        caption.accessibilityIdentifier = "viewer.caption"
        caption.textAlignment = .center
        caption.lineBreakMode = .byTruncatingMiddle
        caption.rounded(7, UIColor.black.withAlphaComponent(0.52))
        caption.clipsToBounds = true
        [photo, line, left, right, caption, rim, lens, power].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
        let drag = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        drag.delegate = self
        addGestureRecognizer(drag)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
    }

    required init?(coder: NSCoder) { fatalError() }

    func display(_ proof: Proof?, size: CGSize = .zero) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        photo.show(proof)
        lens.show(proof)
        imageSize = size
        if proof == nil {
            pan = .zero
            sample = CGPoint(x: 0.5, y: 0.5)
        }
        setNeedsLayout()
        layoutIfNeeded()
        CATransaction.commit()
    }

    @objc func cycle() {
        zoom = zoom == 0 ? 1 : (zoom == 1 ? 2 : 0)
        pan = .zero
        zoomChanged(zoom == 0 ? "" : "\(Int(zoom * 100))%")
        setNeedsLayout()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer.numberOfTouches == 0 { touchStart = touch.location(in: self) }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        !loupe && other.view === self && other is UIPinchGestureRecognizer
    }

    @objc private func drag(_ g: UIPanGestureRecognizer) {
        var delta = g.translation(in: self)
        if g.state == .began {
            multiTouch = false
            let point = g.location(in: self)
            let start = touchStart
            if g.numberOfTouches == 1 {
                delta = CGPoint(x: point.x-start.x, y: point.y-start.y)
            }
            draggingDivider = mode == 2 && abs(start.x-ratio*bounds.width) <= 22 &&
                (!loupe || !rim.frame.contains(start))
        }
        if g.numberOfTouches > 1 { multiTouch = true }
        if g.state == .ended && !loupe && !draggingDivider {
            if !multiTouch && zoom == 0 && abs(delta.x) > max(45,abs(delta.y)) {
                stepPhoto(delta.x < 0 ? 1 : -1)
            }
            return
        }
        guard g.state == .began || g.state == .changed || g.state == .ended else { return }
        if multiTouch && g.numberOfTouches < 2 { return }
        if loupe && multiTouch {
            diameter = min(420, max(100, diameter - delta.y * 0.38))
        } else if draggingDivider && !multiTouch {
            ratio = min(0.96, max(0.04, ratio + delta.x / max(1, bounds.width)))
        } else if loupe {
            // Relative motion lets the finger lift and re-land anywhere on the canvas.
            guard !photoRect.isEmpty else { return }
            let visible = bounds.intersection(photoRect)
            let x = photoRect.minX + sample.x * photoRect.width + delta.x
            let y = photoRect.minY + sample.y * photoRect.height + delta.y
            sample = CGPoint(x: (min(visible.maxX, max(visible.minX, x))-photoRect.minX)/photoRect.width,
                             y: (min(visible.maxY, max(visible.minY, y))-photoRect.minY)/photoRect.height)
        } else if zoom != 0 {
            pan.x += delta.x
            pan.y += delta.y
        } else {
            return
        }
        g.setTranslation(.zero, in: self)
        setNeedsLayout()
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        if loupe {
            powerFactor = min(4, max(1, powerFactor * pow(g.scale, 0.55)))
            power.text = "\(Int((powerFactor * 100).rounded()))%"
        } else {
            guard imageSize.width > 0 else { return }
            let fit = min(bounds.width/imageSize.width, bounds.height/imageSize.height) * traitCollection.displayScale
            zoom = min(max(4, fit), max(fit, (zoom == 0 ? fit : zoom) * g.scale))
            if zoom <= fit { zoom = 0 }
            zoomChanged(zoom == 0 ? "" : "\(Int((zoom * 100).rounded()))%")
        }
        g.scale = 1
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        photo.frame = bounds
        caption.isHidden = !showsCaption || imageSize == .zero || caption.text == nil
        [line, left, right].forEach { $0.isHidden = mode != 2 || imageSize == .zero }
        [rim, lens, power].forEach { $0.isHidden = !loupe || imageSize == .zero }
        guard !bounds.isEmpty, imageSize.width > 0, imageSize.height > 0 else { return }
        let fit = min(bounds.width/imageSize.width, bounds.height/imageSize.height)
        let scale = zoom == 0 ? fit : zoom / max(1, traitCollection.displayScale)
        let w = imageSize.width * scale, h = imageSize.height * scale
        let x = max(0, (w-bounds.width)/2), y = max(0, (h-bounds.height)/2)
        pan = CGPoint(x: min(x,max(-x,pan.x)), y: min(y,max(-y,pan.y)))
        let rect = CGRect(x: bounds.midX - w/2 + pan.x, y: bounds.midY - h/2 + pan.y, width: w, height: h)
        photoRect = rect
        let visible = bounds.intersection(rect)
        let space = min(visible.width, bounds.width - (mode == 2 ? 114 : 76))
        let labelWidth = min(caption.intrinsicContentSize.width + 16, max(0, space))
        caption.frame = CGRect(x: bounds.midX - labelWidth/2, y: visible.minY+8, width: labelWidth, height: 20)
        let split = bounds.width * ratio
        photo.update(image: rect, mode: mode, split: split)
        line.frame = CGRect(x: split, y: 0, width: 1, height: bounds.height)
        left.frame = CGRect(x: 9, y: 9, width: 42, height: 21)
        right.frame = CGRect(x: bounds.width-51, y: 9, width: 42, height: 21)
        guard loupe else { return }
        let r = min(diameter, bounds.width, bounds.height) / 2
        let p = CGPoint(x: rect.minX + sample.x * w, y: rect.minY + sample.y * h)
        let cx = min(bounds.width-r, max(r,p.x)), cy = min(bounds.height-r, max(r,p.y))
        rim.frame = CGRect(x: cx-r, y: cy-r, width: 2*r, height: 2*r)
        rim.layer.cornerRadius = r
        lens.frame = rim.frame.insetBy(dx: 6, dy: 6)
        lens.layer.cornerRadius = max(0,r-6)
        let m = powerFactor
        let target = CGRect(x: lens.bounds.midX+(rect.minX-p.x)*m, y: lens.bounds.midY+(rect.minY-p.y)*m,
                            width: w*m, height: h*m)
        lens.update(image: target, mode: mode, split: lens.bounds.midX+(split-p.x)*m)
        power.frame = CGRect(x: cx-23, y: cy+r-31, width: 46, height: 18)
    }
}

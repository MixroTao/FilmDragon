import UIKit
import UniformTypeIdentifiers

final class PocketEditor: UIViewController {
    var session = PocketSession()
    let pipeline = PocketPipeline()
    let store = OriginalStore()
    var inputs: [URL: Original] = [:]
    var camera: CameraInfo? { session.active.flatMap { inputs[$0]?.camera } }
    var outputName: String { session.active.map { session.recipe.exportName(for: $0) } ?? "" }
    var records: [String] = []
    var folder: URL?
    var picking: PickerMode = .files
    var exportCurrent = false
    var batch: Task<Void, Never>?
    var preview: Task<Void, Never>?
    private(set) var layout: PocketLayout?
    let meter = ProofMeter()
    private let lowerPanel = UIView()
    private let viewer = Viewer()
    private let tools = Adjustments()
    private let rail = UIView(), strip = UIScrollView()
    private let menu = actionButton(L("More"), "ellipsis.circle")
    private let add = actionButton(L("Import RAW"), "plus")
    private let select = actionButton(L("Select"), "checkmark.circle")
    private let fullscreen = actionButton(L("Full screen"), "arrow.up.left.and.arrow.down.right")
    private let zoom = actionButton(L("Zoom · Fit, 100%, 200%"), "magnifyingglass")
    private let loupe = actionButton(L("Loupe"), "circle.circle")
    private let mode = UISegmentedControl(items: ["HDR","SDR",L("Split")])
    private let empty = UIView()
    private let notice = textLabel("", 13, ink: .white)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var multi = false
    private var immersive = false {
        didSet {
            let symbol = immersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
            fullscreen.setImage(UIImage(systemName: symbol), for: .normal)
            fullscreen.accessibilityLabel = L(immersive ? "Exit full screen" : "Full screen")
            view.setNeedsLayout()
        }
    }
    private var currentURL: URL?
    private var captionTimer: Timer?
    private let blocking = UIView(), card = UIView()
    private let status = textLabel("", 15, weight: .semibold)
    private let progress = UIProgressView(progressViewStyle: .default)
    private lazy var cancel = actionButton(L("Cancel"), nil) { [weak self] in self?.batch?.cancel() }
    private var cells: [UIButton] = []
    private var cornerCamera = false
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        cornerCamera ? [.portrait, .landscapeRight] : .all
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { session.active != nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "editor.root"
        view.backgroundColor = Ink.ground
        tools.editor = self
        lowerPanel.backgroundColor = Ink.panel
        rail.backgroundColor = Ink.panel
        rail.addSubview(strip)
        rail.addSubview(select)
        strip.showsHorizontalScrollIndicator = false
        strip.contentInsetAdjustmentBehavior = .never
        strip.accessibilityIdentifier = "editor.thumbnails"
        mode.accessibilityIdentifier = "viewer.mode"
        mode.apportionsSegmentWidthsByContent = true
        mode.selectedSegmentIndex = 0
        mode.selectedSegmentTintColor = Ink.brown
        mode.addAction(UIAction { [weak self] _ in self?.viewer.mode = self?.mode.selectedSegmentIndex ?? 0 }, for: .valueChanged)
        menu.showsMenuAsPrimaryAction = true
        add.showsMenuAsPrimaryAction = true
        select.addAction(UIAction { [weak self] _ in self?.toggleMulti() }, for: .touchUpInside)
        zoom.addAction(UIAction { [weak self] _ in self?.viewer.cycle() }, for: .touchUpInside)
        loupe.accessibilityIdentifier = "viewer.loupe"
        loupe.addAction(UIAction { [weak self] _ in self?.toggleLoupe() }, for: .touchUpInside)
        viewer.zoomChanged = { [weak self] value in
            self?.zoom.accessibilityValue = value.isEmpty ? nil : value
            self?.zoom.setTitle(value, for: .normal)
            self?.zoom.setImage(value.isEmpty ? UIImage(systemName: "magnifyingglass") : nil, for: .normal)
        }
        zoom.accessibilityIdentifier = "viewer.zoom"
        fullscreen.accessibilityIdentifier = "viewer.fullscreen"
        fullscreen.addAction(UIAction { [weak self] _ in self?.immersive.toggle() }, for: .touchUpInside)
        viewer.stepPhoto = { [weak self] delta in self?.step(delta) }
        notice.textAlignment = .center
        notice.numberOfLines = 4
        notice.isUserInteractionEnabled = false
        notice.rounded(12, UIColor.black.withAlphaComponent(0.8))
        notice.isHidden = true
        spinner.hidesWhenStopped = true
        [lowerPanel,viewer,tools,meter,rail,empty,add,mode,fullscreen,zoom,loupe,menu,spinner,notice,blocking].forEach(view.addSubview)
        blocking.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        blocking.isHidden = true
        blocking.addSubview(card)
        card.rounded(20, Ink.panel)
        cancel.tintColor = Ink.accent
        [status, progress, cancel].forEach(card.addSubview)
        setupWelcome()
        view.addInteraction(UIDropInteraction(delegate: self))
        refresh()
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-MobileSample") || args.contains("-MobileCheck") {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            importFiles(files.filter(CameraRAW.accepts).sorted { $0.path < $1.path })
            if args.contains("-MobileCheck") { Task { await runSimulationCheck() } }
        }
        #endif
    }

    private func setupWelcome() {
        let icon = UIImageView()
        if let name = ((Bundle.main.infoDictionary?["CFBundleIcons"] as? NSDictionary)?["CFBundlePrimaryIcon"] as? NSDictionary)?["CFBundleIconFiles"] as? [String] {
            icon.image = name.last.flatMap { UIImage(named: $0) }
        }
        icon.contentMode = .scaleAspectFit
        icon.clipsToBounds = true
        icon.layer.cornerRadius = 19
        icon.layer.cornerCurve = .continuous
        let title = textLabel(L("FilmDragon"), 29, weight: .bold)
        let detail = textLabel("Apple ProRAW   /   Camera RAW", 13, ink: Ink.dim)
        let photos = actionButton("  "+L("Photos"), "photo.on.rectangle", visible: true) { [weak self] in self?.pickPhotos() }
        let files = actionButton("  "+L("Files"), "folder", visible: true) { [weak self] in self?.pick(.files) }
        for label in [title,detail] { label.textAlignment = .center }
        photos.accessibilityIdentifier = "import.photos"
        photos.rounded(15, Ink.brown)
        files.rounded(15)
        empty.bounds.size = CGSize(width: 280, height: 244)
        icon.frame = CGRect(x: 102, y: 0, width: 76, height: 76)
        title.frame = CGRect(x: 0, y: 90, width: 280, height: 39)
        detail.frame = CGRect(x: 0, y: 133, width: 280, height: 19)
        photos.frame = CGRect(x: 3, y: 184, width: 132, height: 52)
        files.frame = CGRect(x: 145, y: 184, width: 132, height: 52)
        [icon, title, detail, photos, files].forEach(empty.addSubview)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        var occlusions: [CGRect] = []
        var division: CGRect?
        var unfolded = false
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            // UIKit observes these reads and invalidates layout when the fold
            // becomes active even if the window size hasn't changed.
            occlusions = view.reservedRegions(kind: .occlusion).map(\.frame)
            let folds = view.reservedRegions(kind: .division, options: [.includeInactive])
            division = folds.first(where: \.isActive)?.frame
            unfolded = !folds.isEmpty && division == nil
            // Only the cover screen has a corner camera and no inner fold.
            let outer = folds.isEmpty && occlusions.contains { r in
                r.width < 60 && r.height < 60 &&
                (r.midX < 90 || r.midX > view.bounds.maxX-90) &&
                (r.midY < 90 || r.midY > view.bounds.maxY-90)
            }
            if outer != cornerCamera {
                cornerCamera = outer
                setNeedsUpdateOfSupportedInterfaceOrientations()
                if outer, let scene = view.window?.windowScene,
                   scene.effectiveGeometry.interfaceOrientation == .landscapeLeft {
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
                }
            }
        }
        #endif
        let p = PocketLayout(bounds: view.bounds, safe: safe, occlusions: occlusions,
                             division: division, unfolded: unfolded, immersive: immersive)
        layout = p
        let bar = p.toolbar, w = bar.width, x = bar.minX, y = bar.minY
        empty.center = CGPoint(x: safe.midX, y: safe.midY)
        let b = min(46, max(32, (w-158)/5))
        add.frame = CGRect(x: x, y: y, width: b, height: 46)
        menu.frame = CGRect(x: bar.maxX-b, y: y, width: b, height: 46)
        loupe.frame = menu.frame.offsetBy(dx: -b, dy: 0)
        zoom.frame = loupe.frame.offsetBy(dx: -b, dy: 0)
        fullscreen.frame = zoom.frame.offsetBy(dx: -b, dy: 0)
        let width = max(0, min(210, w-5*b-6))
        mode.frame = CGRect(x: max(x+b, min(p.modeCenterX-width/2, fullscreen.frame.minX-width-4)), y: y+7, width: width, height: 32)
        viewer.frame = p.canvas
        viewer.showsCaption = !immersive
        tools.isHidden = immersive || session.active == nil
        rail.isHidden = tools.isHidden
        meter.isHidden = tools.isHidden
        lowerPanel.isHidden = tools.isHidden
        if !immersive {
            lowerPanel.frame = view.bounds.divided(atDistance: p.canvas.maxY-view.bounds.minY, from: .minYEdge).remainder
            meter.frame = p.meter
            meter.leadingClearance = p.leadingClearance
            tools.frame = p.tools
            tools.setNeedsLayout()
            rail.frame = p.strip
            let rw = p.strip.width, rh = p.strip.height
            let thumbHeight = min(44, max(1,rh-8))
            strip.frame = CGRect(x: 6, y: 0, width: max(0,rw-54), height: rh)
            select.frame = CGRect(x: rw-46, y: 0, width: 46, height: rh)
            for (i, button) in cells.enumerated() {
                button.frame = CGRect(x: CGFloat(i*57), y: (rh-thumbHeight)/2, width: 52, height: thumbHeight)
            }
            strip.contentSize = CGSize(width: cells.count*57, height: 0)
        }
        spinner.center = CGPoint(x: p.canvas.maxX-20, y: p.canvas.minY+21)
        notice.frame = CGRect(x: p.canvas.minX+12, y: p.canvas.midY-40, width: max(0,p.canvas.width-24), height: 80)
        blocking.frame = view.bounds
        card.bounds.size = CGSize(width: min(310,safe.width-24), height: 144)
        card.center = CGPoint(x: safe.midX, y: safe.midY)
        status.frame = CGRect(x: 20, y: 20, width: card.bounds.width-40, height: 29)
        progress.frame = CGRect(x: 20, y: 64, width: card.bounds.width-40, height: 6)
        cancel.frame = CGRect(x: 15, y: 82, width: card.bounds.width-30, height: 50)
    }

    func working(_ text: String? = nil, _ done: Int = 0, _ total: Int = 1) {
        blocking.isHidden = text == nil
        status.text = text.map { "\($0)   \(min(done+1,total)) / \(total)" }
        progress.progress = Float(done)/Float(max(1,total))
    }

    func alert(_ title: String, _ detail: String) {
        let alert = UIAlertController(title: title, message: detail, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Done"), style: .default))
        present(alert, animated: true)
    }

    private func toggleMulti() {
        multi.toggle()
        if !multi, let focus = session.focus { session.select(focus) }
        refresh()
    }
    private func toggleLoupe() {
        viewer.loupe.toggle()
        loupe.tintColor = viewer.loupe ? Ink.accent : .white
        loupe.accessibilityValue = viewer.loupe ? L("On") : L("Off")
    }
    private func step(_ delta: Int) {
        guard let i = session.focus, session.photos.indices.contains(i+delta) else { return }
        multi = false
        session.select(i+delta)
        refresh()
    }

    func refresh() {
        let blank = session.active == nil
        if blank { immersive = false; multi = false }
        empty.isHidden = !blank
        [add,mode,fullscreen,zoom,loupe,viewer].forEach { $0.isHidden = blank }
        select.tintColor = multi ? Ink.accent : Ink.dim
        select.setImage(UIImage(systemName: multi ? "checkmark.circle.fill" : "checkmark.circle"), for: .normal)
        add.menu = importMenu()
        menu.menu = optionsMenu()
        let changed = currentURL != session.active
        if (currentURL == nil) != blank { setNeedsStatusBarAppearanceUpdate() }
        if changed { immersive = false }
        currentURL = session.active
        if changed || blank {
            preview?.cancel()
            spinner.stopAnimating()
            viewer.display(nil)
            meter.scope.bins = []
            notice.isHidden = true
            captionTimer?.invalidate()
            viewer.captionText = nil
            if let url = currentURL, let camera {
                let name = url.lastPathComponent
                viewer.captionText = name
                let detail = camera.camera + "  ·  " + camera.dimensions
                captionTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] timer in
                    guard let self else { timer.invalidate(); return }
                    self.viewer.captionText = self.viewer.captionText == name ? detail : name
                }
            }
        }
        if cells.count != session.photos.count {
            cells.forEach { $0.removeFromSuperview() }
            cells = session.photos.indices.map { i in
                let shot = session.photos[i]
                let b = UIButton(type: .custom)
                b.accessibilityLabel = shot.url.lastPathComponent
                b.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    session.select(i, multiple: multi)
                    refresh()
                }, for: .touchUpInside)
                b.rounded(7)
                b.clipsToBounds = true
                b.layer.cornerCurve = .continuous
                let image = UIImageView()
                image.image = inputs[shot.url]?.thumb.map { UIImage(cgImage: $0) }
                image.contentMode = .scaleAspectFill
                image.frame = b.bounds
                image.autoresizingMask = [.flexibleWidth,.flexibleHeight]
                image.tag = 100
                b.addSubview(image)
                if image.image == nil { b.setTitle("\(i+1)", for: .normal) }
                let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
                check.frame = CGRect(x: 32, y: 3, width: 16, height: 16)
                check.tintColor = Ink.accent
                check.rounded(8, .black)
                check.tag = 101
                b.addSubview(check)
                strip.addSubview(b)
                return b
            }
        }
        for (i, b) in cells.enumerated() {
            b.layer.borderWidth = session.focus == i ? 2 : 0
            b.layer.borderColor = Ink.accent.cgColor
            b.viewWithTag(101)?.isHidden = !multi || !session.selected.contains(i)
            b.accessibilityTraits = session.selected.contains(i) ? [.button,.selected] : .button
        }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        if let i = session.focus {
            strip.scrollRectToVisible(cells[i].frame, animated: true)
            tools.rebuild()
            if changed { requestProof() }
        }
    }

    func change(rebuild: Bool = true, _ change: (inout Recipe) -> Void) {
        session.edit(change)
        if rebuild { tools.rebuild() } else { tools.update() }
        requestProof(interacting: !rebuild)
    }

    func requestProof(interacting: Bool = false) {
        preview?.cancel()
        guard let url = session.active, let camera else { return }
        let r = session.recipe
        preview = Task { [weak self, pipeline] in
            do {
                if interacting { try await Task.sleep(for: .milliseconds(90)) }
                self?.spinner.startAnimating()
                for quick in interacting ? [true,false] : [false] {
                    if interacting && !quick { try await Task.sleep(for: .milliseconds(230)) }
                    let proof = try await pipeline.proof(url, camera: camera, recipe: r, quick: quick)
                    try Task.checkCancellation()
                    let size = r.output.dimensions(width: camera.width, height: camera.height)
                    self?.viewer.display(proof, size: CGSize(width: size.width, height: size.height))
                    if !quick, let self, let i = session.focus, let thumb = proof.thumbnail {
                        inputs[url]?.thumb = thumb
                        cells[i].setTitle(nil, for: .normal)
                        (cells[i].viewWithTag(100) as? UIImageView)?.image = UIImage(cgImage: thumb)
                    }
                    self?.meter.scope.bins = proof.bins
                    self?.notice.isHidden = true
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.viewer.display(nil)
                self?.notice.text = error.localizedDescription
                self?.notice.isHidden = false
            }
            self?.spinner.stopAnimating()
        }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        Task { await pipeline.releaseMemory() }
    }

    private func optionsMenu() -> UIMenu {
        var list: [UIMenuElement] = []
        if session.active != nil {
            list += [
                UIAction(title: L("Copy adjustments"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.copyAdjustments() },
                UIAction(title: L("Paste adjustments"), image: UIImage(systemName: "doc.on.clipboard"),
                         attributes: session.clipboard == nil || session.selected.isEmpty ? .disabled : []) { [weak self] _ in self?.paste() },
                UIAction(title: L("Apply to all")) { [weak self] _ in self?.paste(all: true) },
                UIAction(title: L("Select all")) { [weak self] _ in self?.allPhotos() },
                UIMenu(options: .displayInline, children: [
                    UIAction(title: L("Remove selected"), attributes: session.selected.isEmpty ? .disabled : .destructive) { [weak self] _ in self?.remove(false) },
                    UIAction(title: L("Clear filmstrip"), attributes: .destructive) { [weak self] _ in self?.remove(true) }
                ])
            ]
        }
        list += [UIAction(title: L("Check HDR files")) { [weak self] _ in self?.pick(.check) },
                 UIAction(title: L("Export log")) { [weak self] _ in
                     guard let self else { return }
                     alert(L("Export log"), records.isEmpty ? L("No exports yet") : records.suffix(40).joined(separator: "\n"))
                 },
                 UIAction(title: L("Help")) { [weak self] _ in
                     self?.alert(L("FilmDragon"), L("Loupe gestures") + "\n\n" + L("Film data adapted by FilmDragon from spektrafilm by Andrea Volpato."))
                 }]
        return UIMenu(children: list)
    }

    private func remove(_ all: Bool) {
        let urls = session.remove(all: all)
        for url in urls { inputs.removeValue(forKey: url) }
        Task { await pipeline.releaseMemory(); await store.discard(urls) }
        refresh()
    }

    @objc private func copyAdjustments() { session.copyGrade(); menu.menu = optionsMenu() }
    @objc private func pasteCurrent() { paste() }
    private func paste(all: Bool = false) {
        session.pasteGrade(all: all)
        refresh()
        requestProof()
    }
    @objc private func allPhotos() { multi = true; session.selectAll(); refresh() }
    @objc private func loupeKey() { toggleLoupe() }
    @objc private func zoomKey() { viewer.cycle() }
    @objc private func previous() { step(-1) }
    @objc private func nextPhoto() { step(1) }

    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? {
        guard session.active != nil, batch == nil, presentedViewController == nil else { return [] }
        return [("c",#selector(copyAdjustments)), ("v",#selector(pasteCurrent)), ("a",#selector(allPhotos)),
                ("0",#selector(zoomKey)), ("[",#selector(previous)), ("]",#selector(nextPhoto)), ("z",#selector(loupeKey))].map {
            UIKeyCommand(input: $0.0, modifierFlags: $0.0 == "z" ? [] : .command, action: $0.1)
        }
    }
}

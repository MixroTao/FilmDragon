import Foundation
#if SWIFT_PACKAGE
import FilmCore
#endif

/// All frames are in the editor's coordinates. Only a live division separates
/// the panes. The safe rectangle can be asymmetric even on the outer display.
struct PocketLayout {
    let toolbar, canvas, strip, meter, tools: CGRect
    let sidebar: Bool
    let modeCenterX, leadingClearance: CGFloat

    init(bounds: CGRect, safe: CGRect, occlusions: [CGRect] = [],
         division: CGRect? = nil, unfolded: Bool = false, immersive: Bool = false) {
        var area = safe
        let barHeight: CGFloat = safe.minY > bounds.minY ? 46 : 56
        var top = safe.minY + barHeight
        // A short camera/status region can inset the entire side. Only the
        // toolbar needs that inset when the rest of the side is clear.
        for edge in [CGRectEdge.minXEdge, .maxXEdge] {
            let left = edge == .minXEdge
            let inset = left ? safe.minX - bounds.minX : bounds.maxX - safe.maxX
            guard inset > 0 else { continue }
            let obstacles = occlusions.filter { left ? $0.minX < safe.minX : $0.maxX > safe.maxX }
            guard let end = obstacles.map(\.maxY).max(), end <= safe.minY + safe.height * 0.30 else { continue }
            top = max(top, end)
            if left { area.origin.x = bounds.minX }
            area.size.width += inset
        }
        top = min(top, safe.maxY)
        let body = CGRect(x: area.minX, y: top, width: area.width, height: area.maxY-top)
        let barInset: CGFloat = safe.minY == bounds.minY ? 10 : 2
        toolbar = CGRect(x: safe.minX+barInset, y: (safe.minY+top-46)/2,
                         width: max(0, safe.width-2*barInset), height: 46)
        let fold = division.flatMap { body.intersects($0) ? $0 : nil }
        let vertical = fold.flatMap { $0.height > $0.width ? $0 : nil }
        let horizontal = fold.flatMap { $0.width > $0.height ? $0 : nil }
        sidebar = vertical != nil || (horizontal == nil && bounds.width > bounds.height && body.width >= 530)
        if let vertical { modeCenterX = (toolbar.minX + vertical.minX)/2 }
        else { modeCenterX = toolbar.midX }
        leadingClearance = vertical.map { $0.width/2 } ?? 0

        guard !immersive else {
            canvas = body
            strip = .zero
            meter = .zero
            tools = .zero
            return
        }

        // Scale only the plot. Preserve the readout and the padding in ProofMeter.
        func meterHeight(_ original: CGFloat, padding: CGFloat) -> CGFloat {
            guard unfolded else { return original }
            return original - (max(0, original-padding)/3).rounded()
        }

        if sidebar {
            let panel = min(340, max(270, (body.width * 0.36).rounded()))
            let split = vertical?.midX ?? body.maxX - panel
            let (viewer, controls) = body.divided(atDistance: split-body.minX, from: .minXEdge)
            let rail = min(54, viewer.height/5)
            let (thumbs, preview) = viewer.divided(atDistance: rail, from: .maxYEdge)
            canvas = preview
            strip = thumbs.divided(atDistance: leadingClearance, from: .maxXEdge).remainder
            // Reserve room for six RAW sliders before growing the graph.
            let graph = min(208, max(64, controls.height-362), controls.height*0.36)
            (meter, tools) = controls.divided(atDistance: meterHeight(graph.rounded(), padding: graph >= 100 ? 40 : 27), from: .minYEdge)
        } else {
            // On a wide upright display keep enough height for a full-width
            // 4:3 photo. The histogram shares the thumbnail row in this layout.
            var tray = min(432, (body.height * 0.48).rounded())
            if body.width >= 540 { tray = min(tray, max(324, body.height-ceil(body.width*0.75))) }
            let split = horizontal?.midY ?? body.maxY-tray
            let (preview, controls) = body.divided(atDistance: split-body.minY, from: .minYEdge)
            canvas = preview
            let clearance = horizontal.map { $0.height/2 } ?? 0
            let lower = controls.divided(atDistance: clearance, from: .minYEdge).remainder
            let rail = min(88, max(64, (body.height*0.116).rounded()), lower.height*0.32)
            let (row, panel) = lower.divided(atDistance: meterHeight(rail, padding: 27), from: .minYEdge)
            let width = min(316, max(174, (row.width*0.47).rounded()), row.width*0.58)
            (meter, strip) = row.divided(atDistance: width, from: .maxXEdge)
            tools = panel
        }
    }
}

struct PocketSession {
    struct Grade: Equatable {
        var develop = Develop()
        var film = Film()
    }
    struct Photo {
        let url: URL
        var grade = Grade()
    }
    private(set) var photos: [Photo] = []
    private(set) var selected = IndexSet()
    private(set) var focus: Int?
    private(set) var clipboard: Grade?
    var output: Output = {
        var settings = Output()
        settings.delivery = .appleHEIC
        settings.parallel = 1
        return settings
    }()
    private var jpegQuality = 95
    private(set) var custom = false
    private(set) var customEdge = 2048

    var active: URL? { focus.map { photos[$0].url } }
    var recipe: Recipe {
        var result = Recipe()
        result.output = output
        if let i = focus {
            result.develop = photos[i].grade.develop
            result.film = photos[i].grade.film
        }
        return result
    }
    var jobs: [(URL, Recipe)] {
        selected.map { i in
            var r = Recipe()
            r.develop = photos[i].grade.develop
            r.film = photos[i].grade.film
            r.output = output
            return (photos[i].url, r)
        }
    }

    mutating func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let first = photos.count
        photos += urls.map { Photo(url: $0) }
        select(first)
    }

    mutating func select(_ index: Int, multiple: Bool = false) {
        guard photos.indices.contains(index) else { return }
        if multiple && selected.contains(index) {
            selected.remove(index)
            if focus == index { focus = selected.first ?? index }
        } else {
            if !multiple { selected.removeAll() }
            selected.insert(index)
            focus = index
        }
    }

    mutating func selectAll() { selected = IndexSet(photos.indices) }

    mutating func remove(all: Bool) -> [URL] {
        let indices = all ? IndexSet(photos.indices) : selected
        let urls = indices.map { photos[$0].url }
        for i in indices.reversed() { photos.remove(at: i) }
        let next = min(focus ?? 0, photos.count - 1)
        focus = nil
        selected.removeAll()
        if next >= 0 { select(next) }
        return urls
    }

    mutating func edit(_ change: (inout Recipe) -> Void) {
        guard let i = focus else { return }
        var r = recipe
        change(&r)
        photos[i].grade = Grade(develop: r.develop, film: r.film)
        if r.output.delivery != output.delivery {
            if output.delivery != .appleHEIC { jpegQuality = output.quality }
            r.output.quality = r.output.delivery == .appleHEIC ? 95 : jpegQuality
        }
        output = r.output
    }

    mutating func chooseSize(edge: Int?, isCustom: Bool = false) {
        custom = isCustom
        if isCustom, let edge { customEdge = min(65535, max(1, edge)) }
        output.longEdge = isCustom ? customEdge : edge
    }

    mutating func copyGrade() { clipboard = focus.map { photos[$0].grade } }
    mutating func pasteGrade(all: Bool = false) {
        if all, let i = focus {
            let grade = photos[i].grade
            for j in photos.indices { photos[j].grade = grade }
        } else if let clipboard {
            for j in selected { photos[j].grade = clipboard }
        }
    }
}

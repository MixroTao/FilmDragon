import Foundation
#if SWIFT_PACKAGE
import FilmCore
#endif

/// Input is the safe content rectangle, in points. A folded screen, a partial
/// window and an external display can all change it while editing a photo.
struct PocketLayout {
    let canvas, strip, tools: CGRect
    let sidebar: Bool

    init(safe: CGRect, regular: Bool, immersive: Bool = false) {
        let w = safe.width, h = safe.height
        sidebar = w >= 640 || (regular && w >= 580) || (w >= 540 && h <= 440)
        guard !immersive else {
            canvas = safe
            strip = .zero
            tools = .zero
            return
        }
        let panel = sidebar ? min(372, max(268, (w * 0.39).rounded()))
                            : min(342, (h * 0.42).rounded())
        let rail = min(h / 6, h < 480 ? 54 : 66)
        let (controls, viewer) = safe.divided(atDistance: panel, from: sidebar ? .maxXEdge : .maxYEdge)
        tools = controls
        (strip, canvas) = viewer.divided(atDistance: rail, from: .maxYEdge)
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

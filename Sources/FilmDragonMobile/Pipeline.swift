import Foundation
import ImageIO
import CoreGraphics
import os

struct Proof {
    let hdr, sdr: CGImage
    let bins: [Int]

    var thumbnail: CGImage? {
        let k = 160 / CGFloat(max(sdr.width,sdr.height))
        let w = max(1, Int(CGFloat(sdr.width)*k)), h = max(1, Int(CGFloat(sdr.height)*k))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(sdr, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}

/// A single queue owns the renderer and the one cached linear negative.
/// No concurrent full-size buffers across photos, even during a batch.
actor PocketPipeline {
    private var engine: Renderer?
    private var cached: (url: URL, settings: Develop, edge: Int?, pixels: RawFrame)?

    func releaseMemory() {
        cached = nil
        engine = nil
    }

    private func renderer() throws -> Renderer {
        if let engine { return engine }
        let new = try Renderer()
        engine = new
        return new
    }

    func inspect(_ file: URL) throws -> HDRInspection {
        try autoreleasepool { try renderer().inspectHDR(file) }
    }

    func proof(_ url: URL, camera: CameraInfo, recipe: Recipe, quick: Bool) throws -> Proof {
        try autoreleasepool {
            try Task.checkCancellation()
            let renderer = try renderer()
            var r = recipe
            let limit = quick ? 1280 : 4096
            r.output.longEdge = min(r.output.longEdge ?? limit, limit)
            let frame = try render(url, camera, r, preview: true)
            try Task.checkCancellation()
            let bins = frame.statistics().histogram
            do {
                let encoded = try renderer.encode(frame)
                try Task.checkCancellation()
                let pair = try encoded.displayImages()
                #if targetEnvironment(simulator)
                if pair.hdr.contentHeadroom <= 1 {
                    return try Proof(hdr: frame.preview(hdr: true), sdr: pair.sdr, bins: bins)
                }
                #endif
                return Proof(hdr: pair.hdr, sdr: pair.sdr, bins: bins)
            } catch {
                #if targetEnvironment(simulator)
                // Simulator runtimes can lack hardware HEIF encoding. Still exercise
                // the display with both masters. Export never substitutes a codec.
                guard r.output.delivery == .appleHEIC, !(error is CancellationError) else { throw error }
                return try Proof(hdr: frame.preview(hdr: true), sdr: frame.preview(hdr: false), bins: bins)
                #else
                throw error
                #endif
            }
        }
    }

    func export(_ url: URL, camera: CameraInfo, recipe: Recipe, folder: URL) throws -> URL {
        try autoreleasepool {
            try Task.checkCancellation()
            let frame = try render(url, camera, recipe, preview: false)
            try Task.checkCancellation()
            let image = try renderer().encode(frame)
            try Task.checkCancellation()
            var version = 1
            while true {
                let dest = folder.appendingPathComponent(recipe.exportName(for: url, copy: version))
                do {
                    try image.write(to: dest, overwrite: false)
                    return dest
                } catch CocoaError.fileWriteFileExists { version += 1 }
            }
        }
    }

    private func render(_ url: URL, _ camera: CameraInfo, _ recipe: Recipe, preview: Bool) throws -> Frame {
        let renderer = try renderer()
        let longest = max(camera.width, camera.height)
        let size = recipe.output.dimensions(width: camera.width, height: camera.height)
        let end = max(size.width, size.height)
        // Request a small margin for decoder rounding. Final dimensions always
        // come from the oriented, native camera size, even for a fractional scale.
        let edge = end + 8 < longest ? end + 8 : nil
        var d = Develop()
        d.temperature = recipe.develop.temperature
        d.tint = recipe.develop.tint
        let raw: RawFrame
        if preview, let last = cached, last.url == url, last.settings == d, last.edge == edge {
            raw = last.pixels
        } else {
            cached = nil
            #if !targetEnvironment(simulator)
            let budget = os_proc_available_memory()
            let bytes = recipe.film.enabled && recipe.film.texture.enabled ? 52 : 34
            if budget > 0, size.width * size.height * bytes + 96_000_000 > budget {
                throw DragonError(L("Not enough memory. Choose a smaller photo size."))
            }
            #endif
            raw = try autoreleasepool { try renderer.decode(url, develop: d, maxEdge: edge) }
            if preview { cached = (url, d, edge, raw) }
        }
        try Task.checkCancellation()
        let result = try renderer.develop(raw, recipe: recipe, targetSize: size)
        guard result.width == size.width, result.height == size.height else {
            throw DragonError("Cannot resize the HDR image.")
        }
        return result
    }
}

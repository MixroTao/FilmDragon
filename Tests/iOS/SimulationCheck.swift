#if DEBUG && targetEnvironment(simulator)
import UIKit
import UniformTypeIdentifiers

/// Invoked only by a simulator Debug build launched with -MobileCheck.
/// Use a real local DNG supplied to the simulator's Documents directory.
extension PocketEditor {
    func runSimulationCheck() async {
        let directory = URL.documentsDirectory
        let report = directory.appendingPathComponent("Check.txt")
        let scratch = directory.appendingPathComponent("Proofs-"+UUID().uuidString)
        var log = ""
        func note(_ text: String) {
            log += text + "\n"
            try? log.write(to: report, atomically: true, encoding: .utf8)
        }
        do {
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
            note(scratch.lastPathComponent)
            await batch?.value
            guard let url = session.active, let camera else { throw DragonError("Missing RAW") }
            note("Input \(camera.camera) \(camera.dimensions)")
            await preview?.value
            let provider = NSItemProvider()
            let uti = UTType(filenameExtension: url.pathExtension) ?? .rawImage
            provider.registerFileRepresentation(forTypeIdentifier: uti.identifier, fileOptions: [], visibility: .all) { completion in
                completion(url, false, nil)
                return nil
            }
            let staged = try await store.read(.photo(provider,nil))
            guard staged.camera.width == camera.width, staged.camera.height == camera.height else {
                throw DragonError("Provider dimensions")
            }
            await store.discard([staged.url])
            note("Provider OK")
            for delivery in Delivery.allCases {
                do {
                    var r = session.recipe
                    r.output.delivery = delivery
                    r.film.enabled = delivery == .ultraJPEG
                    let encoded = try await pipeline.export(url, camera: camera, recipe: r, folder: scratch)
                    let check = try await pipeline.inspect(encoded)
                    let size = r.output.dimensions(width: camera.width, height: camera.height)
                    guard check.width == size.width, check.height == size.height,
                          check.iso || check.legacy, check.peak.isFinite else {
                        throw DragonError("Unexpected dimensions or gain map")
                    }
                    note("\(delivery.rawValue) \(check.width)x\(check.height) headroom \(check.headroom) peak \(check.peak)")
                    if delivery == .ultraJPEG {
                        let copy = try await pipeline.export(url, camera: camera, recipe: r, folder: scratch)
                        guard copy.lastPathComponent == r.exportName(for: url, copy: 2) else { throw DragonError("Duplicate name") }
                        note("Duplicate OK")
                    }
                } catch { note("ERROR \(delivery.rawValue) \(error.localizedDescription)") }
            }
            note(log.contains("ERROR") ? "FAILED" : "READY")
        } catch { note("FAILED \(error.localizedDescription)") }
    }
}
#endif

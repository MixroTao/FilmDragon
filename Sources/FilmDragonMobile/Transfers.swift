import UIKit
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

struct Original {
    let url: URL
    let camera: CameraInfo
    var thumb: CGImage?
}

enum InputItem {
    case file(URL)
    case photo(NSItemProvider, String?)
}

enum PickerMode { case files, folder, check }
enum Destination { case photos, folder(URL), share }

/// NSItemProvider URLs expire as soon as their callback returns. Stage the
/// original file inside the callback, in a private directory per photo.
actor OriginalStore {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("Originals", isDirectory: true)

    init() { try? FileManager.default.removeItem(at: root) }

    func discard(_ urls: [URL]) {
        for url in urls where url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == root.path {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
    }

    func read(_ item: InputItem) async throws -> Original {
        let directory = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            let url: URL
            switch item {
            case .file(let file):
                let access = file.startAccessingSecurityScopedResource()
                defer { if access { file.stopAccessingSecurityScopedResource() } }
                let dest = directory.appendingPathComponent(file.lastPathComponent)
                var result: Result<Void, Error>?
                var failure: NSError?
                NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &failure) {
                    source in result = Result { try FileManager.default.copyItem(at: source, to: dest) }
                }
                if let failure { throw failure }
                guard let result else { throw DragonError("Cannot read this image.") }
                try result.get()
                url = dest
            case .photo(let provider, let id):
                if let type = CameraRAW.preferredIdentifier(provider.registeredTypeIdentifiers) {
                    url = try await Self.stage(provider, type: type, in: directory)
                } else if provider.hasItemConformingToTypeIdentifier(UTType.rawImage.identifier) {
                    url = try await Self.stage(provider, type: UTType.rawImage.identifier, in: directory)
                } else if let id {
                    url = try await Self.original(id, in: directory)
                } else {
                    throw DragonError(L("Choose a ProRAW or camera RAW original."))
                }
            }
            try Task.checkCancellation()
            return try autoreleasepool {
                let source = CameraRAW.source(for: url)
                guard source != nil || CameraRAW.isRAF(url) else {
                    throw DragonError(L("Choose a ProRAW or camera RAW original."))
                }
                let camera = try Renderer.inspect(url)
                let options: [CFString: Any] = [kCGImageSourceThumbnailMaxPixelSize: 176,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceCreateThumbnailFromImageIfAbsent: true]
                let thumb = source.flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
                return Original(url: url, camera: camera, thumb: thumb)
            }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private static func stage(_ provider: NSItemProvider, type: String, in directory: URL) async throws -> URL {
        let suggested = (provider.suggestedName as NSString?)?.lastPathComponent
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type) { file, error in
                continuation.resume(with: Result {
                    if let error { throw error }
                    guard let file else { throw DragonError("Cannot read this image.") }
                    let stem = suggested.flatMap { ["", ".", "..", "/"].contains($0) ? nil : $0 } ?? file.lastPathComponent
                    var dest = directory.appendingPathComponent(stem)
                    if type == CameraRAW.rafIdentifier || CameraRAW.isRAF(file) {
                        dest = dest.deletingPathExtension().appendingPathExtension("RAF")
                    } else if !CameraRAW.accepts(dest) {
                        let ext = CameraRAW.accepts(file) ? file.pathExtension : UTType(type)?.preferredFilenameExtension ?? "dng"
                        dest = dest.deletingPathExtension().appendingPathExtension(ext)
                    }
                    try FileManager.default.copyItem(at: file, to: dest)
                    return dest
                })
            }
        }
    }

    private static func original(_ id: String, in directory: URL) async throws -> URL {
        // Edited Photos assets can vend only HEIC through the picker. Request
        // the actual photo resource, never a rendered UIImage.
        let permission = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard permission == .authorized || permission == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
              let raw = PHAssetResource.assetResources(for: asset).first(where: {
                  ($0.type == .photo || $0.type == .alternatePhoto) &&
                  (CameraRAW.preferredIdentifier([$0.uniformTypeIdentifier]) != nil ||
                   ($0.originalFilename as NSString).pathExtension.lowercased() == "raf")
              }) else { throw DragonError(L("Original unavailable. Import the original RAW from Files.")) }
        let dest = directory.appendingPathComponent((raw.originalFilename as NSString).lastPathComponent)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: raw, toFile: dest, options: options)
        return dest
    }
}

extension PocketEditor: PHPickerViewControllerDelegate, UIDocumentPickerDelegate, UIDropInteractionDelegate {
    func importMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: L("Photos"), image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in self?.pickPhotos() },
            UIAction(title: L("Files"), image: UIImage(systemName: "folder")) { [weak self] _ in self?.pick(.files) }
        ])
    }

    func pickPhotos() {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.preferredAssetRepresentationMode = .current
        config.selectionLimit = 0
        config.selection = .ordered
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            self?.load(results.map { .photo($0.itemProvider, $0.assetIdentifier) })
        }
    }

    func pick(_ mode: PickerMode) {
        picking = mode
        let types: [UTType] = mode == .folder ? [.folder] : (mode == .check ? [.image] : CameraRAW.importTypes)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = mode != .folder
        picker.delegate = self
        if mode == .folder { picker.directoryURL = folder }
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        switch picking {
        case .files: importFiles(urls)
        case .folder:
            if let first = urls.first { folder = first; export(.folder(first)) }
        case .check:
            Task {
                var lines = [String]()
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let report = try await pipeline.inspect(url)
                        let result = report.iso || report.legacy
                            ? String(format: L("Headroom %.2f× · Decoded peak %.2f×"), report.headroom, report.peak)
                            : L("No gain map detected by Image I/O.")
                        lines.append(url.lastPathComponent+"\n"+result)
                    } catch { lines.append(error.localizedDescription) }
                }
                alert(L("Check HDR files"), lines.joined(separator: "\n\n"))
            }
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        batch == nil && session.hasItemsConforming(toTypeIdentifiers: CameraRAW.importTypes.map(\.identifier))
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        load(session.items.map { .photo($0.itemProvider, nil) })
    }

    func importFiles(_ urls: [URL]) { load(urls.map { .file($0) }) }

    private func load(_ items: [InputItem]) {
        guard !items.isEmpty, batch == nil else { return }
        batch = Task {
            var added = [URL](), failures = [String]()
            for (i,item) in items.enumerated() {
                if Task.isCancelled { break }
                working(L("Import RAW"), i, items.count)
                do {
                    let original = try await store.read(item)
                    inputs[original.url] = original
                    added.append(original.url)
                } catch {
                    if !Task.isCancelled { failures.append(error.localizedDescription) }
                }
            }
            session.add(added)
            working()
            batch = nil
            refresh()
            if !failures.isEmpty { alert(L("Import RAW"), Set(failures).sorted().joined(separator: "\n")) }
        }
    }

    func exportMenu() -> UIMenu {
        func items(_ one: Bool) -> [UIAction] {
            [UIAction(title: L("Save to Photos"), image: UIImage(systemName: "photo.badge.plus")) { [weak self] _ in
                self?.export(.photos, current: one)
            }, UIAction(title: L("Save to Files"), image: UIImage(systemName: "folder")) { [weak self] _ in
                self?.exportCurrent = one
                self?.pick(.folder)
            }, UIAction(title: L("Share"), image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
                self?.export(.share, current: one)
            }]
        }
        var children: [UIMenuElement] = items(false)
        if session.selected.count > 1 {
            children.append(UIMenu(title: L("Export current photo"), children: items(true)))
        }
        return UIMenu(title: L("Export selected photos"), children: children)
    }

    private func export(_ destination: Destination, current: Bool = false) {
        guard batch == nil, let active = session.active else { return }
        let directory: URL
        let direct: Bool
        if case .folder(let url) = destination {
            directory = url
            direct = true
        } else {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            direct = false
        }
        let jobs = (direct ? exportCurrent : current) ? [(active,session.recipe)] : session.jobs
        guard !jobs.isEmpty else { return }
        preview?.cancel()
        batch = Task { [self] in
            var files: [URL] = []
            var failures: [String] = []
            var sharing = false
            let scoped = direct && directory.startAccessingSecurityScopedResource()
            defer {
                if scoped { directory.stopAccessingSecurityScopedResource() }
                if !direct && !sharing { try? FileManager.default.removeItem(at: directory) }
                batch = nil
                working()
                requestProof()
            }
            do {
                if !direct { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
                if case .photos = destination {
                    let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                    guard permission == .authorized || permission == .limited else {
                        throw DragonError(L("Allow adding photos in Settings or save to Files."))
                    }
                }
                for (index, job) in jobs.enumerated() {
                    guard !Task.isCancelled, let camera = inputs[job.0]?.camera else { break }
                    working(L("HDR export"), index, jobs.count)
                    do {
                        let url = try await pipeline.export(job.0, camera: camera, recipe: job.1, folder: directory)
                        if case .photos = destination {
                            try await PHPhotoLibrary.shared().performChanges {
                                let request = PHAssetCreationRequest.forAsset()
                                let options = PHAssetResourceCreationOptions()
                                options.originalFilename = url.lastPathComponent
                                request.addResource(with: .photo, fileURL: url, options: options)
                            }
                        }
                        files.append(url)
                        switch destination {
                        case .share: break
                        case .photos, .folder: records.append("✓  "+url.lastPathComponent)
                        }
                    } catch {
                        if Task.isCancelled { break }
                        let message = job.0.lastPathComponent+" · "+error.localizedDescription
                        failures.append(message)
                        records.append(message)
                    }
                }
                if case .share = destination, !files.isEmpty, !Task.isCancelled {
                    let sheet = UIActivityViewController(activityItems: files, applicationActivities: nil)
                    sheet.popoverPresentationController?.sourceView = view
                    sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
                    sheet.completionWithItemsHandler = { [weak self] _, completed, _, _ in
                        if completed { self?.records += files.map { "✓  "+$0.lastPathComponent } }
                        try? FileManager.default.removeItem(at: directory)
                        if !failures.isEmpty { self?.alert(L("Export log"), failures.joined(separator: "\n")) }
                    }
                    sharing = true
                    present(sheet, animated: true)
                } else {
                    let title = Task.isCancelled ? L("Cancelled") : L("HDR export")
                    alert(title, (["\(files.count) / \(jobs.count)"] + failures).joined(separator: "\n"))
                }
            } catch { alert(L("HDR export"), error.localizedDescription) }
        }
    }
}

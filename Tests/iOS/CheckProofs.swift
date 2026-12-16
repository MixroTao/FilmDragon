import Foundation
import CoreImage
import ImageIO

// Run with macOS Swift against the original files made by SimulationCheck.
// A simulator's simulated display may advertise only SDR.
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let report = try String(contentsOf: root.appendingPathComponent("Check.txt"), encoding: .utf8)
guard report.hasSuffix("READY\n"), let name = report.split(separator: "\n").first,
      name.hasPrefix("Proofs-"), !name.contains("/") else { fatalError(report) }
let directory = root.appendingPathComponent(String(name))
let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
let ctx = CIContext()
guard files.count == 4, files.contains(where: { $0.lastPathComponent.hasSuffix("_V2.jpg") }) else {
    fatalError("Expected three carriers and a versioned duplicate")
}
for url in files {
    autoreleasepool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              CGImageSourceCopyAuxiliaryDataInfoAtIndex(source,0,kCGImageAuxiliaryDataTypeISOGainMap) != nil,
              let image = CIImage(contentsOf: url, options: [.expandToHDR:true,.toneMapHDRtoSDR:false]),
              abs(image.contentHeadroom - 1000/203) < 0.004 else { fatalError("Incorrect gain map") }
        let y = CIVector(x: 0.2627, y: 0.678, z: 0.0593, w: 0)
        let luma = image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": y, "inputGVector": y, "inputBVector": y])
        let maxY = luma.applyingFilter("CIAreaMaximum", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var pixel = SIMD4<Float>(repeating: .nan)
        ctx.render(maxY, toBitmap: &pixel, rowBytes: 16, bounds: maxY.extent,
                   format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)!)
        guard pixel.x.isFinite, pixel.x > 0 else { fatalError("Empty output") }
        print(url.pathExtension, image.extent.size, "headroom", image.contentHeadroom, "peak", pixel.x)
    }
}
print("PASS")

import AppKit
import CoreImage
import Foundation
import WheelCore

/// Command-line check of the pipeline on photos:
///   BehindTheWheel --compare a.jpg b.jpg c.jpg [--out folder]
/// Prints the faces found and how similar each pair of photos is, and can save the aligned crops.
enum CompareTool {
    static func run(_ args: [String]) {
        var paths = args
        var outDir: URL?
        if let i = paths.firstIndex(of: "--out"), i + 1 < paths.count {
            outDir = URL(fileURLWithPath: paths[i + 1])
            paths.removeSubrange(i...(i + 1))
        }
        let analyzer = FaceAnalyzer()
        if let e = analyzer.loadError { print("Model: \(e)"); exit(1) }
        print("Model: \(analyzer.embedder!.source.path)")

        var embeddings: [(String, [Float])] = []
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
                  let pb = pixelBuffer(img) else { print("\(url.lastPathComponent): can't read"); continue }
            var c = ProcessorConfig()
            c.wantFrameImage = false
            let a = analyzer.analyze(pb, config: c, index: 0, time: Date())
            let name = url.lastPathComponent
            guard let f = a.primary else { print("\(name): no face"); continue }
            let q = f.quality.flatMap(QualityRules.problem) ?? "ok"
            print(String(format: "%@: %d face(s), eyes %.0f px, sharpness %.0f, brightness %.2f, quality %@, %.1f ms (embed %.1f ms) — %@",
                         name, a.faces.count, f.five?.eyeDistance ?? 0, f.sharpness, f.brightness,
                         f.captureQuality.map { String(format: "%.2f", $0) } ?? "–", a.ms.total, a.ms.embed, q))
            if let e = f.embedding { embeddings.append((name, e)) }
            if let outDir, let crop = f.aligned, let data = FaceAnalyzer.jpeg(crop) {
                try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                try? data.write(to: outDir.appendingPathComponent("aligned-\(url.deletingPathExtension().lastPathComponent).jpg"))
            }
        }
        if embeddings.count > 1 {
            print("\nSimilarity (1 = identical, above ~0.4 = same person):")
            for i in 0..<embeddings.count {
                for j in (i + 1)..<embeddings.count {
                    print(String(format: "  %.3f  %@  ↔  %@", Embedding.similarity(embeddings[i].1, embeddings[j].1),
                                 embeddings[i].0, embeddings[j].0))
                }
            }
        }
    }

    private static func pixelBuffer(_ img: CGImage) -> CVPixelBuffer? {
        guard let pb = FaceAnalyzer.makeBuffer(img.width, img.height) else { return nil }
        CIContext().render(CIImage(cgImage: img), to: pb, bounds: CGRect(x: 0, y: 0, width: img.width, height: img.height),
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return pb
    }
}

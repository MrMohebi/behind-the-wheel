import CoreML
import CoreVideo
import Foundation
import WheelCore

/// Runs the AuraFace model: an aligned 112×112 face in, 512 numbers out.
final class FaceEmbedder {
    let model: MLModel
    let inputName: String
    let outputName: String
    let source: URL

    enum LoadError: LocalizedError {
        case notFound
        var errorDescription: String? {
            "The face model (FaceEmbedding.mlmodel) is missing. Run scripts/fetch-model.sh and rebuild."
        }
    }

    init() throws {
        let url = try FaceEmbedder.locateCompiledModel()
        let config = MLModelConfiguration()
        config.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: config)
        inputName = model.modelDescription.inputDescriptionsByName.keys.first ?? "faceImage"
        outputName = model.modelDescription.outputDescriptionsByName.keys.first ?? "embedding"
        source = url
    }

    /// `face` must be a 112×112 BGRA pixel buffer. Returns an L2-normalised embedding.
    func embed(_ face: CVPixelBuffer) throws -> [Float] {
        let input = try MLDictionaryFeatureProvider(dictionary: [inputName: MLFeatureValue(pixelBuffer: face)])
        let out = try model.prediction(from: input)
        guard let arr = out.featureValue(for: outputName)?.multiArrayValue else { return [] }
        var v = [Float](repeating: 0, count: arr.count)
        if arr.dataType == .float32 {
            arr.withUnsafeBufferPointer(ofType: Float.self) { p in
                for i in 0..<min(v.count, p.count) { v[i] = p[i] }
            }
        } else {
            for i in 0..<arr.count { v[i] = arr[i].floatValue }
        }
        return Embedding.normalized(v)
    }

    /// The app bundle ships a compiled model. When run with `swift run`, the plain .mlmodel in
    /// Models/ is compiled once and cached in Application Support.
    private static func locateCompiledModel() throws -> URL {
        if let url = Bundle.main.url(forResource: "FaceEmbedding", withExtension: "mlmodelc") { return url }

        var candidates: [URL] = []
        if let r = Bundle.main.url(forResource: "FaceEmbedding", withExtension: "mlmodel") { candidates.append(r) }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("Models/FaceEmbedding.mlmodel"))
        var dir = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<6 {
            guard let d = dir else { break }
            candidates.append(d.appendingPathComponent("Models/FaceEmbedding.mlmodel"))
            dir = d.deletingLastPathComponent()
        }
        guard let raw = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw LoadError.notFound
        }
        let cache = AppPaths.support.appendingPathComponent("FaceEmbedding.mlmodelc")
        let attrs = try? FileManager.default.attributesOfItem(atPath: raw.path)
        let stamp = cache.appendingPathComponent(".source-size")
        let expected = "\((attrs?[.size] as? Int) ?? 0)"
        if FileManager.default.fileExists(atPath: cache.path),
           (try? String(contentsOf: stamp, encoding: .utf8)) == expected {
            return cache
        }
        let compiled = try MLModel.compileModel(at: raw)
        try? FileManager.default.removeItem(at: cache)
        try FileManager.default.moveItem(at: compiled, to: cache)
        try? expected.write(to: stamp, atomically: true, encoding: .utf8)
        return cache
    }
}

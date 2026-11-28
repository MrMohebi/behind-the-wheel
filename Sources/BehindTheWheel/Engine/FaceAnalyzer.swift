import AppKit
import CoreImage
import CoreVideo
import Foundation
import Vision
import WheelCore

/// Settings the analyser needs, copied from the main thread.
struct ProcessorConfig {
    var people: [PersonSnapshot] = []
    var threshold: Float = 0.4
    var anyFaceCounts = false
    /// Seconds between processed frames.
    var interval: TimeInterval = 1
    /// Keep a picture of the whole frame (Lab and enrolment only).
    var wantFrameImage = false
}

struct DetectedFace: Identifiable {
    let id = UUID()
    /// Normalised 0…1 box, bottom-left origin (Vision's convention).
    var box: CGRect
    /// Landmarks in image pixels, bottom-left origin.
    var five: FivePoints?
    var yaw: Double?
    var pitch: Double?
    var roll: Double?
    var captureQuality: Float?
    /// The 112×112 crop the model sees.
    var aligned: CGImage?
    var brightness: Double = 0
    var sharpness: Double = 0
    var embedding: [Float]?
    var match: MatchResult?
    var quality: FaceQualityInput?

    var isTrusted: Bool { match?.match?.keepsUnlocked == true }
    var label: String {
        if let m = match?.match { return "\(m.name) \(String(format: "%.2f", m.score))" }
        if embedding == nil { return "face" }
        if let best = match?.scores.first { return "unknown (\(best.name) \(String(format: "%.2f", best.score)))" }
        return "unknown"
    }
}

/// One camera frame taken through every step of the pipeline, with how long each step took.
struct FrameAnalysis: Identifiable {
    let id = UUID()
    var index: Int
    var time: Date
    var imageSize: CGSize
    var frameBrightness: Double
    var frame: CGImage?
    var interval: TimeInterval
    var faces: [DetectedFace] = []
    var threshold: Float
    var anyFaceCounts: Bool
    var ms = StepTimes()
    var present = false
    var reason = ""
    var modelMissing = false
    var isStep = false

    var primary: DetectedFace? { faces.first }

    struct StepTimes {
        var capture = 0.0, detect = 0.0, align = 0.0, embed = 0.0, match = 0.0
        var total: Double { capture + detect + align + embed + match }
    }
}

/// The face pipeline: find faces, line them up, turn them into numbers, compare, decide.
/// Used from one queue at a time (the camera queue), which is why it is marked @unchecked Sendable.
final class FaceAnalyzer: @unchecked Sendable {
    let embedder: FaceEmbedder?
    let loadError: String?
    private let ci = CIContext(options: [.cacheIntermediates: false])
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let maxFaces = 4

    init() {
        do {
            embedder = try FaceEmbedder()
            loadError = nil
        } catch {
            embedder = nil
            loadError = error.localizedDescription
        }
    }

    func analyze(_ pb: CVPixelBuffer, config: ProcessorConfig, index: Int, time: Date) -> FrameAnalysis {
        var t = CFAbsoluteTimeGetCurrent()
        func lap() -> Double { let n = CFAbsoluteTimeGetCurrent(); defer { t = n }; return (n - t) * 1000 }

        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        let image = CIImage(cvPixelBuffer: pb)
        var a = FrameAnalysis(index: index, time: time, imageSize: CGSize(width: w, height: h),
                              frameBrightness: Self.meanBrightness(pb), interval: config.interval,
                              threshold: config.threshold, anyFaceCounts: config.anyFaceCounts)
        a.modelMissing = embedder == nil
        if config.wantFrameImage {
            let scale = min(1, 960 / Double(w))
            let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            a.frame = ci.createCGImage(small, from: small.extent, format: .RGBA8, colorSpace: srgb)
        }
        a.ms.capture = lap()

        // 2. Find faces and their landmarks.
        let landmarks = VNDetectFaceLandmarksRequest()
        let quality = VNDetectFaceCaptureQualityRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up, options: [:])
        try? handler.perform([landmarks])
        var observations = (landmarks.results ?? []).sorted { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }
        observations = Array(observations.prefix(Self.maxFaces))
        var qualities: [UUID: Float] = [:]
        if !observations.isEmpty {
            quality.inputFaceObservations = observations
            try? handler.perform([quality])
            for q in quality.results ?? [] { if let v = q.faceCaptureQuality { qualities[q.uuid] = v } }
        }
        a.ms.detect = lap()

        let size = CGSize(width: w, height: h)
        var faces: [DetectedFace] = observations.map { o in
            var f = DetectedFace(box: o.boundingBox)
            f.yaw = o.yaw?.doubleValue
            f.pitch = o.pitch?.doubleValue
            f.roll = o.roll?.doubleValue
            f.captureQuality = qualities[o.uuid]
            f.five = Self.fivePoints(o, size: size)
            return f
        }

        // 3. Line each face up with the model's template.
        var crops: [CVPixelBuffer?] = []
        for i in faces.indices {
            guard let five = faces[i].five, let tr = five.alignmentTransform() else { crops.append(nil); continue }
            let affine = CGAffineTransform(a: tr.a, b: tr.b, c: -tr.b, d: tr.a, tx: tr.tx, ty: tr.ty)
            let rect = CGRect(x: 0, y: 0, width: 112, height: 112)
            let aligned = image.transformed(by: affine).cropped(to: rect)
            let buffer = Self.makeBuffer(112, 112)
            if let buffer {
                ci.render(aligned, to: buffer, bounds: rect, colorSpace: srgb)
                let (b, s) = Self.brightnessAndSharpness(buffer)
                faces[i].brightness = b
                faces[i].sharpness = s
            }
            faces[i].aligned = ci.createCGImage(aligned, from: rect, format: .RGBA8, colorSpace: srgb)
            faces[i].quality = FaceQualityInput(
                faceCount: observations.count, eyeDistancePixels: five.eyeDistance,
                captureQuality: faces[i].captureQuality, brightness: faces[i].brightness,
                sharpness: faces[i].sharpness, yaw: faces[i].yaw, pitch: faces[i].pitch, roll: faces[i].roll)
            crops.append(buffer)
        }
        a.ms.align = lap()

        // 4. Turn each face into 512 numbers.
        if let embedder {
            for i in faces.indices {
                if let crop = crops[i] { faces[i].embedding = try? embedder.embed(crop) }
            }
        }
        a.ms.embed = lap()

        // 5. Compare with the saved faces.
        for i in faces.indices {
            if let e = faces[i].embedding {
                faces[i].match = Matcher.match(e, against: config.people, threshold: config.threshold)
            }
        }
        a.ms.match = lap()
        a.faces = faces

        // 6. Decide.
        if faces.isEmpty {
            a.present = false
            a.reason = "No face in view"
        } else if config.anyFaceCounts {
            a.present = true
            a.reason = faces.count == 1 ? "A face is in view (any face counts)" : "\(faces.count) faces in view (any face counts)"
        } else if let trusted = faces.first(where: \.isTrusted), let m = trusted.match?.match {
            a.present = true
            a.reason = "Recognised \(m.name): \(String(format: "%.2f", m.score)) ≥ \(String(format: "%.2f", config.threshold))"
        } else {
            a.present = false
            if embedder == nil {
                a.reason = "Face found, but the face model is missing"
            } else if let best = faces.compactMap({ $0.match?.scores.first }).max(by: { $0.score < $1.score }) {
                if best.score >= config.threshold {
                    a.reason = "Recognised \(best.name), who doesn't keep the Mac unlocked"
                } else {
                    a.reason = "Face not recognised: best \(best.name) \(String(format: "%.2f", best.score)) < \(String(format: "%.2f", config.threshold))"
                }
            } else if config.people.allSatisfy({ $0.embeddings.isEmpty }) {
                a.reason = "Face found, but no faces are saved yet"
            } else {
                a.reason = "Face found, but it couldn't be lined up"
            }
        }
        return a
    }

    // MARK: Helpers

    private static func fivePoints(_ o: VNFaceObservation, size: CGSize) -> FivePoints? {
        guard let lm = o.landmarks else { return nil }
        func pts(_ r: VNFaceLandmarkRegion2D?) -> [Point2] {
            (r?.pointsInImage(imageSize: size) ?? []).map { Point2(Double($0.x), Double($0.y)) }
        }
        // Pupils are the best eye centres; fall back to the eye outlines.
        var eyeA = pts(lm.leftPupil), eyeB = pts(lm.rightPupil)
        if eyeA.isEmpty || eyeB.isEmpty { eyeA = pts(lm.leftEye); eyeB = pts(lm.rightEye) }
        var crest = pts(lm.noseCrest)
        if crest.isEmpty { crest = pts(lm.nose) }
        return FivePoints.from(eyeA: eyeA, eyeB: eyeB, noseCrest: crest, outerLips: pts(lm.outerLips))
    }

    static func makeBuffer(_ w: Int, _ h: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
                                      kCVPixelBufferCGImageCompatibilityKey: true]
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        return pb
    }

    /// Mean brightness 0…1 of a BGRA frame, sampled on a grid.
    static func meanBrightness(_ pb: CVPixelBuffer) -> Double {
        guard CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_32BGRA else { return 0 }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
        var sum = 0.0, n = 0.0
        for y in stride(from: 0, to: h, by: max(1, h / 36)) {
            for x in stride(from: 0, to: w, by: max(1, w / 64)) {
                let p = base + y * row + x * 4
                sum += 0.114 * Double(p[0]) + 0.587 * Double(p[1]) + 0.299 * Double(p[2])
                n += 1
            }
        }
        return n > 0 ? sum / n / 255 : 0
    }

    /// Brightness 0…1 and variance of the Laplacian (sharpness) of the 112×112 face.
    static func brightnessAndSharpness(_ pb: CVPixelBuffer) -> (Double, Double) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return (0, 0) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
        var gray = [Double](repeating: 0, count: w * h)
        var sum = 0.0
        for y in 0..<h {
            for x in 0..<w {
                let p = base + y * row + x * 4
                let g = 0.114 * Double(p[0]) + 0.587 * Double(p[1]) + 0.299 * Double(p[2])
                gray[y * w + x] = g
                sum += g
            }
        }
        // Only the middle of the crop, so the black border of a face near the frame edge doesn't count.
        var lap: [Double] = []
        lap.reserveCapacity((w - 32) * (h - 32))
        for y in 16..<(h - 16) {
            for x in 16..<(w - 16) {
                let c = gray[y * w + x]
                lap.append(gray[(y - 1) * w + x] + gray[(y + 1) * w + x] + gray[y * w + x - 1] + gray[y * w + x + 1] - 4 * c)
            }
        }
        let mean = lap.reduce(0, +) / Double(max(1, lap.count))
        let variance = lap.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, lap.count))
        return (sum / Double(w * h) / 255, variance)
    }

    static func jpeg(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }
}

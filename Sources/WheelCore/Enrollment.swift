import Foundation

/// Measurements of one face, used to decide whether it's good enough to save as a sample.
public struct FaceQualityInput: Sendable, Equatable {
    public var faceCount: Int
    public var eyeDistancePixels: Double
    /// Apple's face capture quality, 0…1, when available.
    public var captureQuality: Float?
    /// Mean brightness of the aligned face, 0…1.
    public var brightness: Double
    /// Variance of the Laplacian of the aligned face: higher is sharper.
    public var sharpness: Double
    /// Head angles in radians, when Vision provides them.
    public var yaw: Double?
    public var pitch: Double?
    public var roll: Double?

    public init(faceCount: Int, eyeDistancePixels: Double, captureQuality: Float?, brightness: Double,
                sharpness: Double, yaw: Double?, pitch: Double?, roll: Double?) {
        self.faceCount = faceCount; self.eyeDistancePixels = eyeDistancePixels
        self.captureQuality = captureQuality; self.brightness = brightness; self.sharpness = sharpness
        self.yaw = yaw; self.pitch = pitch; self.roll = roll
    }
}

public enum QualityRules {
    public static let minEyeDistance = 36.0
    public static let minBrightness = 0.15
    public static let maxBrightness = 0.93
    public static let minSharpness = 20.0
    public static let minCaptureQuality: Float = 0.2
    public static let maxRoll = 0.45

    /// The first problem with this face for saving it as a sample, or nil if it's fine.
    public static func problem(_ q: FaceQualityInput) -> String? {
        if q.faceCount == 0 { return "No face in view" }
        if q.faceCount > 1 { return "More than one face in view — only the person being added" }
        if q.eyeDistancePixels < minEyeDistance { return "Move a little closer to the camera" }
        if q.brightness < minBrightness { return "Too dark — add some light" }
        if q.brightness > maxBrightness { return "Too bright — avoid direct light on the face" }
        if q.sharpness < minSharpness { return "Blurry — hold still" }
        if let r = q.roll, abs(r) > maxRoll { return "Keep your head level" }
        if let c = q.captureQuality, c < minCaptureQuality { return "Low quality — face the camera, better light" }
        return nil
    }
}

public enum PoseHint: String, Sendable, Codable {
    case straight, turned, tilted
}

public struct EnrollmentStep: Sendable, Equatable {
    public var title: String
    public var instruction: String
    /// Saved as the sample's condition label.
    public var condition: String
    public var pose: PoseHint
    public var glasses: Bool
    public var samplesNeeded: Int

    public init(title: String, instruction: String, condition: String, pose: PoseHint, glasses: Bool, samplesNeeded: Int = 3) {
        self.title = title; self.instruction = instruction; self.condition = condition
        self.pose = pose; self.glasses = glasses; self.samplesNeeded = samplesNeeded
    }

    /// Whether the head angle fits this step. Lenient: angles from Vision are rough,
    /// and the direction of "left" in Vision's numbers isn't something to rely on.
    public func poseProblem(yaw: Double?, pitch: Double?) -> String? {
        switch pose {
        case .straight:
            if let y = yaw, abs(y) > 0.35 { return "Look straight at the camera" }
        case .turned:
            if let y = yaw, abs(y) < 0.15 { return "Turn your head a little more" }
            if let y = yaw, abs(y) > 0.9 { return "Not so far — keep both eyes visible" }
        case .tilted:
            if let p = pitch, abs(p) < 0.08 { return "Tilt your head a little more" }
        }
        return nil
    }
}

public enum EnrollmentPlan {
    /// The full guided capture: without glasses, with glasses, then a different light.
    public static func steps(includeGlasses: Bool = true, includeLighting: Bool = true) -> [EnrollmentStep] {
        var s: [EnrollmentStep] = []
        func add(_ glasses: Bool) {
            let g = glasses ? "Glasses" : "No glasses"
            let lead = glasses ? "Put your glasses on. " : (includeGlasses ? "Take your glasses off. " : "")
            s.append(.init(title: "\(g) · straight", instruction: lead + "Look straight at the camera.",
                           condition: "\(g) · straight", pose: .straight, glasses: glasses, samplesNeeded: 4))
            s.append(.init(title: "\(g) · turn left", instruction: "Turn your head slightly to the left.",
                           condition: "\(g) · left", pose: .turned, glasses: glasses))
            s.append(.init(title: "\(g) · turn right", instruction: "Turn your head slightly to the right.",
                           condition: "\(g) · right", pose: .turned, glasses: glasses))
            s.append(.init(title: "\(g) · look up", instruction: "Tilt your head slightly up.",
                           condition: "\(g) · up", pose: .tilted, glasses: glasses))
            s.append(.init(title: "\(g) · look down", instruction: "Tilt your head slightly down, as if reading.",
                           condition: "\(g) · down", pose: .tilted, glasses: glasses))
        }
        add(false)
        if includeGlasses { add(true) }
        if includeLighting {
            s.append(.init(title: "Different light", instruction: "Change the light: dim it, turn on a lamp, or sit somewhere else. Then look at the camera.",
                           condition: "Other light", pose: .straight, glasses: false, samplesNeeded: 4))
        }
        return s
    }
}

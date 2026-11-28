import Foundation

/// A 2D point in plain Doubles, so this file needs no CoreGraphics.
public struct Point2: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    public static func + (a: Point2, b: Point2) -> Point2 { Point2(a.x + b.x, a.y + b.y) }
    public static func - (a: Point2, b: Point2) -> Point2 { Point2(a.x - b.x, a.y - b.y) }
    public static func * (a: Point2, k: Double) -> Point2 { Point2(a.x * k, a.y * k) }
    public func dot(_ o: Point2) -> Double { x * o.x + y * o.y }
    public var length: Double { (x * x + y * y).squareRoot() }
}

/// Rotation + uniform scale + translation:  p' = [a -b; b a] p + (tx, ty).
/// The same shape as CGAffineTransform(a: a, b: b, c: -b, d: a, tx: tx, ty: ty).
public struct SimilarityTransform: Equatable, Sendable {
    public var a: Double
    public var b: Double
    public var tx: Double
    public var ty: Double

    public init(a: Double, b: Double, tx: Double, ty: Double) {
        self.a = a; self.b = b; self.tx = tx; self.ty = ty
    }

    public func apply(_ p: Point2) -> Point2 {
        Point2(a * p.x - b * p.y + tx, b * p.x + a * p.y + ty)
    }
    public var scale: Double { (a * a + b * b).squareRoot() }
    public var rotation: Double { atan2(b, a) }

    /// Least-squares similarity transform taking `src` onto `dst` (Umeyama, no reflection).
    public static func estimate(from src: [Point2], to dst: [Point2]) -> SimilarityTransform? {
        guard src.count == dst.count, src.count >= 2 else { return nil }
        let n = Double(src.count)
        let ms = src.reduce(Point2(0, 0), +) * (1 / n)
        let md = dst.reduce(Point2(0, 0), +) * (1 / n)
        var num1 = 0.0, num2 = 0.0, den = 0.0
        for (s, d) in zip(src, dst) {
            let p = s - ms, q = d - md
            num1 += p.x * q.x + p.y * q.y
            num2 += p.x * q.y - p.y * q.x
            den += p.x * p.x + p.y * p.y
        }
        guard den > 1e-9 else { return nil }
        let a = num1 / den, b = num2 / den
        return SimilarityTransform(a: a, b: b, tx: md.x - (a * ms.x - b * ms.y), ty: md.y - (b * ms.x + a * ms.y))
    }
}

/// The five face points the recognition model was trained on, in a 112×112 crop.
public enum ArcFaceTemplate {
    public static let size = 112.0

    /// InsightFace's template, top-left origin (y grows downwards):
    /// image-left eye, image-right eye, nose tip, image-left mouth corner, image-right mouth corner.
    public static let topLeftOrigin: [Point2] = [
        Point2(38.2946, 51.6963), Point2(73.5318, 51.5014), Point2(56.0252, 71.7366),
        Point2(41.5493, 92.3655), Point2(70.7299, 92.2041),
    ]

    /// The same points with a bottom-left origin, which is what Vision and Core Image use.
    public static let bottomLeftOrigin: [Point2] = topLeftOrigin.map { Point2($0.x, size - $0.y) }
}

/// The five landmark points of one face, in image pixels with a bottom-left origin.
public struct FivePoints: Equatable, Sendable {
    public var leftEye: Point2     // the eye on the image's left
    public var rightEye: Point2
    public var nose: Point2
    public var leftMouth: Point2
    public var rightMouth: Point2

    public var array: [Point2] { [leftEye, rightEye, nose, leftMouth, rightMouth] }
    public var eyeDistance: Double { (rightEye - leftEye).length }

    public init(leftEye: Point2, rightEye: Point2, nose: Point2, leftMouth: Point2, rightMouth: Point2) {
        self.leftEye = leftEye; self.rightEye = rightEye; self.nose = nose
        self.leftMouth = leftMouth; self.rightMouth = rightMouth
    }

    /// Builds the five points from landmark contours (Vision's eye, nose crest and outer lip points).
    /// Uses the eye line, so it still works when the head is tilted.
    public static func from(eyeA: [Point2], eyeB: [Point2], noseCrest: [Point2], outerLips: [Point2]) -> FivePoints? {
        guard !eyeA.isEmpty, !eyeB.isEmpty, !noseCrest.isEmpty, outerLips.count >= 2 else { return nil }
        func mean(_ ps: [Point2]) -> Point2 { ps.reduce(Point2(0, 0), +) * (1 / Double(ps.count)) }
        var l = mean(eyeA), r = mean(eyeB)
        if l.x > r.x { swap(&l, &r) }
        let across = r - l
        guard across.length > 1e-6 else { return nil }
        let unit = across * (1 / across.length)
        // "Down the face" is the eye line turned 90° clockwise (bottom-left origin: y up).
        let down = Point2(unit.y, -unit.x)
        let mid = (l + r) * 0.5
        // Nose tip: the crest point furthest down the face.
        let nose = noseCrest.max { ($0 - mid).dot(down) < ($1 - mid).dot(down) }!
        // Mouth corners: the lip points furthest along the eye line each way.
        let lm = outerLips.min { $0.dot(unit) < $1.dot(unit) }!
        let rm = outerLips.max { $0.dot(unit) < $1.dot(unit) }!
        return FivePoints(leftEye: l, rightEye: r, nose: nose, leftMouth: lm, rightMouth: rm)
    }

    /// The transform that maps these image points onto the 112×112 template (bottom-left origin).
    public func alignmentTransform() -> SimilarityTransform? {
        SimilarityTransform.estimate(from: array, to: ArcFaceTemplate.bottomLeftOrigin)
    }
}

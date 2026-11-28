import Foundation
import WheelCore

// Plain checks for WheelCore. Run with:  swift run wheel-checks

var failures = 0
var count = 0
func check(_ ok: Bool, _ what: String, file: String = #file, line: Int = #line) {
    count += 1
    if !ok { failures += 1; print("FAIL line \(line): \(what)") }
}
func near(_ a: Double, _ b: Double, _ tol: Double = 1e-6) -> Bool { abs(a - b) <= tol }

// MARK: Alignment

do {
    // A known transform must be recovered exactly.
    let truth = SimilarityTransform(a: 0.4 * cos(0.3), b: 0.4 * sin(0.3), tx: -20, ty: 15)
    let src = [Point2(300, 400), Point2(420, 405), Point2(360, 340), Point2(310, 270), Point2(410, 272)]
    let dst = src.map(truth.apply)
    let est = SimilarityTransform.estimate(from: src, to: dst)!
    check(near(est.a, truth.a) && near(est.b, truth.b) && near(est.tx, truth.tx, 1e-4) && near(est.ty, truth.ty, 1e-4),
          "estimate recovers a known similarity transform")
    check(SimilarityTransform.estimate(from: [Point2(1, 1), Point2(1, 1)], to: [Point2(0, 0), Point2(1, 1)]) == nil,
          "estimate rejects identical source points")
}

do {
    // An upright face (bottom-left origin, y up): eyes at y=500, nose lower, mouth lowest.
    let eyeL = [Point2(390, 500), Point2(410, 500)], eyeR = [Point2(490, 500), Point2(510, 500)]
    let crest = [Point2(450, 490), Point2(450, 460), Point2(450, 440)]
    let lips = [Point2(415, 400), Point2(450, 405), Point2(485, 400), Point2(450, 390)]
    let five = FivePoints.from(eyeA: eyeR, eyeB: eyeL, noseCrest: crest, outerLips: lips)!
    check(five.leftEye == Point2(400, 500) && five.rightEye == Point2(500, 500), "eyes sorted image-left first")
    check(five.nose == Point2(450, 440), "nose tip is the lowest crest point")
    check(five.leftMouth == Point2(415, 400) && five.rightMouth == Point2(485, 400), "mouth corners are the extremes")
    let t = five.alignmentTransform()!
    let mapped = five.array.map(t.apply)
    let err = zip(mapped, ArcFaceTemplate.bottomLeftOrigin).map { ($0 - $1).length }.max()!
    check(err < 6, "aligned points land near the template (max error \(err))")
    check(abs(t.rotation) < 0.05, "upright face needs almost no rotation")

    // Tilt the same face by 30°: alignment should undo the tilt.
    let angle = 30.0 * .pi / 180
    func rot(_ p: Point2) -> Point2 {
        Point2(cos(angle) * (p.x - 450) - sin(angle) * (p.y - 450) + 450, sin(angle) * (p.x - 450) + cos(angle) * (p.y - 450) + 450)
    }
    let tilted = FivePoints.from(eyeA: eyeL.map(rot), eyeB: eyeR.map(rot), noseCrest: crest.map(rot), outerLips: lips.map(rot))!
    let t2 = tilted.alignmentTransform()!
    check(near(t2.rotation, -angle, 0.05), "tilted face is rotated back (\(t2.rotation))")
}

// MARK: Matching

func vec(_ seed: Int) -> [Float] {
    var g = UInt64(seed) &* 6364136223846793005 &+ 1442695040888963407
    return Embedding.normalized((0..<512).map { _ in
        g = g &* 6364136223846793005 &+ 1442695040888963407
        return Float(Int64(bitPattern: g >> 11) % 2000) / 1000 - 1
    })
}
func blend(_ a: [Float], _ b: [Float], _ k: Float) -> [Float] { Embedding.normalized(zip(a, b).map { $0 * (1 - k) + $1 * k }) }

do {
    let me = vec(1), other = vec(2)
    check(near(Double(Embedding.similarity(me, me)), 1, 1e-4), "a vector matches itself")
    check(abs(Embedding.similarity(me, other)) < 0.15, "random vectors are unrelated")

    let owner = Person(name: "Me", isOwner: true, samples: [
        FaceSample(condition: "No glasses · straight", embedding: me, thumbnail: nil),
        FaceSample(condition: "Glasses · straight", embedding: blend(me, vec(3), 0.5), thumbnail: nil),
    ])
    let friend = Person(name: "Sara", isOwner: false, samples: [FaceSample(condition: "x", embedding: other, thumbnail: nil)])
    let empty = Person(name: "Nobody", isOwner: false)
    let snaps = [owner, friend, empty].map(PersonSnapshot.init)

    let r = Matcher.match(blend(me, vec(3), 0.45), against: snaps, threshold: 0.4)
    check(r.scores.count == 2, "people without samples are skipped")
    check(r.match?.name == "Me" && r.match?.bestCondition == "Glasses · straight", "best sample wins (glasses look)")
    let stranger = Matcher.match(vec(9), against: snaps, threshold: 0.4)
    check(stranger.match == nil, "a stranger is not matched")

    let a = SampleAnalysis.analyse([owner, friend])
    check(a.ownerWeakest != nil && a.closestOther?.name == "Sara", "analysis finds weakest sample and closest other")
    if let s = a.suggestedThreshold { check(s >= 0.25 && s <= 0.7, "suggested threshold in range (\(s))") } else { check(false, "has suggestion") }
}

// MARK: Presence timer

do {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }
    var p = PresenceTracker(config: PresenceConfig(absenceTimeout: 120, warningDuration: 15), now: t0)

    check(p.observe(present: true, at: at(1)) == [], "seen: nothing to do")
    check(p.observe(present: false, at: at(2)) == [] && p.phase == .away(since: at(1)), "not seen: away since last seen")
    check(p.tick(at: at(100)) == [], "still within the timeout")
    check(p.tick(at: at(106)) == [.showWarning(lockAt: at(121))], "warning in the last 15 s")
    check(p.tick(at: at(107)) == [], "warning is shown once")
    check(p.observe(present: true, at: at(110)) == [.hideWarning] && p.phase == .present, "coming back cancels the warning")

    _ = p.observe(present: false, at: at(111))
    _ = p.tick(at: at(226))
    check(p.tick(at: at(230.5)) == [.hideWarning, .lock], "locks after 2 minutes away")
    check(p.tick(at: at(240)) == [], "locks only once")

    _ = p.pause(.screenLocked, at: at(241))
    check(p.tick(at: at(900)) == [] && p.phase == .paused(.screenLocked), "nothing happens while the screen is locked")
    _ = p.resume(.screenLocked, at: at(1000))
    check(p.phase == .present && p.tick(at: at(1100)) == [], "unlocking starts a fresh timeout")

    // Two pauses: the timer stays paused until both are lifted.
    _ = p.pause(.userPaused, at: at(1101))
    _ = p.pause(.cameraUnavailable, at: at(1102))
    _ = p.resume(.userPaused, at: at(1103))
    check(p.phase == .paused(.cameraUnavailable), "still paused while another reason remains")
    _ = p.resume(.cameraUnavailable, at: at(1200))
    check(!p.isPaused && p.lastSeen == at(1200), "resumed after the last pause")

    // A pause during a warning hides it.
    _ = p.observe(present: false, at: at(1201))
    _ = p.tick(at: at(1310))
    check(p.pause(.asleep, at: at(1311)) == [.hideWarning], "sleeping hides the warning")
    _ = p.resume(.asleep, at: at(1400))

    // "I'm here" during a warning.
    _ = p.tick(at: at(1510))
    check(p.confirmPresent(at: at(1511)) == [.hideWarning] && p.phase == .present, "I'm here resets the timer")

    // Short Lab timeout shorter than the warning: warning from the start.
    var q = PresenceTracker(config: PresenceConfig(absenceTimeout: 5, warningDuration: 15), now: t0)
    check(q.observe(present: false, at: at(0.5)) == [.showWarning(lockAt: at(5))], "short timeout warns at once")
    check(q.tick(at: at(5)) == [.hideWarning, .lock], "and locks at the timeout")
    q.restart(at: at(6))
    check(q.phase == .present, "dry run restarts the cycle")

    // A frame taken just before a tick but delivered after it must not hide the warning.
    var late = PresenceTracker(config: PresenceConfig(absenceTimeout: 8, warningDuration: 4), now: t0)
    check(late.tick(at: at(4)) == [.showWarning(lockAt: at(8))], "warning at 4 s")
    check(late.observe(present: false, at: at(3.98)) == [], "a late frame doesn't hide the warning")
    check(late.tick(at: at(4.25)) == [], "and the warning isn't shown twice")

    // Making the timeout longer during a warning hides it again.
    var r = PresenceTracker(config: PresenceConfig(absenceTimeout: 20, warningDuration: 10), now: t0)
    _ = r.observe(present: false, at: at(1))
    check(r.tick(at: at(12)) == [.showWarning(lockAt: at(20))], "warning shown")
    r.config.absenceTimeout = 120
    check(r.tick(at: at(13)) == [.hideWarning], "longer timeout hides the warning")
}

// MARK: Quality and enrolment

do {
    let good = FaceQualityInput(faceCount: 1, eyeDistancePixels: 80, captureQuality: 0.6, brightness: 0.5, sharpness: 150, yaw: 0, pitch: 0, roll: 0)
    check(QualityRules.problem(good) == nil, "a good face passes")
    var two = good; two.faceCount = 2
    check(QualityRules.problem(two)?.contains("More than one") == true, "two faces rejected")
    var far = good; far.eyeDistancePixels = 20
    check(QualityRules.problem(far)?.contains("closer") == true, "small face rejected")
    var dark = good; dark.brightness = 0.05
    check(QualityRules.problem(dark)?.contains("dark") == true, "dark face rejected")
    var blur = good; blur.sharpness = 5
    check(QualityRules.problem(blur)?.contains("Blurry") == true, "blurry face rejected")

    let steps = EnrollmentPlan.steps()
    check(steps.count == 11, "full plan has 11 steps (\(steps.count))")
    check(steps.contains { $0.glasses } && steps.contains { !$0.glasses }, "plan covers with and without glasses")
    check(EnrollmentPlan.steps(includeGlasses: false).allSatisfy { !$0.glasses }, "glasses steps can be left out")
    let turn = steps.first { $0.pose == .turned }!
    check(turn.poseProblem(yaw: 0.0, pitch: nil) != nil && turn.poseProblem(yaw: 0.4, pitch: nil) == nil, "turn step needs a turned head")
    check(steps[0].poseProblem(yaw: nil, pitch: nil) == nil, "missing angles never block a step")
}

print(failures == 0 ? "All \(count) checks passed." : "\(failures) of \(count) checks failed.")
exit(failures == 0 ? 0 : 1)

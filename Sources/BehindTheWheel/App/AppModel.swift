import AppKit
import AVFoundation
import Combine
import Foundation
import WheelCore

/// Connects everything: camera → face pipeline → away timer → warning and lock.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let settings = AppSettings()
    let store = FaceStore()
    let log = EventLog()
    let camera = CameraService()
    let processor = FrameProcessor()

    @Published private(set) var tracker: PresenceTracker
    @Published private(set) var latest: FrameAnalysis?
    @Published private(set) var clock = Date()
    @Published private(set) var cameraRunning = false
    @Published private(set) var cameraDetail = "Starting…"
    @Published private(set) var permission = CameraService.permission
    @Published private(set) var lastAction: (time: Date, text: String)?
    @Published private(set) var warningLockAt: Date?

    // Lab. Its test settings only apply while the Lab window is open.
    @Published private(set) var labFrame: FrameAnalysis?
    @Published var labVisible = false { didSet { if labVisible != oldValue { labVisibilityChanged() } } }
    @Published var labPaused = false { didSet { if labPaused != oldValue { labPausedChanged() } } }
    @Published var labDryRun = true
    @Published var labShortTimer = false { didSet { applyTimerConfig() } }
    @Published var labTimeout: Double = 10 { didSet { applyTimerConfig() } }
    @Published var labWalkStep: Int?
    @Published var labMirror = true
    @Published var labMessage: String?

    // Faces
    @Published private(set) var enrollment: EnrollmentSession?
    /// A window to open ("lab" or "faces"); the menu bar icon opens it.
    @Published var windowRequest: String?

    private var watcher: SystemWatcher?
    private var bag = Set<AnyCancellable>()
    private var ticker: Timer?
    private var pauses = Set<PauseReason>()
    private var userPaused = false
    private var screenLocked = false
    private var asleep = false
    private var displayAsleep = false
    private var cameraWanted = false
    private var cameraStartedAt: Date?
    private var lastFrameAt: Date?
    private var lastPresent: Bool?
    private var lastSeenName: String?

    var modelError: String? { processor.analyzer.loadError }

    private init() {
        tracker = PresenceTracker(config: PresenceConfig(absenceTimeout: settings.absenceTimeout,
                                                         warningDuration: settings.warningDuration), now: Date())
        camera.onFrame = { [processor] pb, time in processor.handle(pb, at: time) }
        camera.onState = { [weak self] running, detail in self?.cameraStateChanged(running, detail) }
        processor.onResult = { [weak self] a in self?.handle(a) }
    }

    /// Called once at launch.
    func start() {
        log.add(.info, "Behind the Wheel started")
        if let e = modelError { log.add(.error, e) }
        if let e = store.lastError { log.add(.error, e) }
        watcher = SystemWatcher { [weak self] e in self?.systemEvent(e) }

        settings.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.applyTimerConfig(); self?.syncProcessor(); self?.refreshState() }
        }.store(in: &bag)
        store.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncProcessor(); self?.refreshState() }
        }.store(in: &bag)

        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        applyDeveloperOptions()
        syncProcessor()
        if permission == .notDetermined {
            CameraService.requestPermission { [weak self] ok in
                guard let self else { return }
                permission = CameraService.permission
                log.add(ok ? .info : .error, ok ? "Camera permission granted" : "Camera permission denied")
                refreshState()
            }
        }
        refreshState()
    }

    /// Options for testing without a real face in front of the camera:
    ///   --test-image photo.jpg   use this file instead of the camera (re-read when it changes)
    ///   --open lab|faces         open a window at launch
    ///   --lab-short-timer 8      start the Lab with an 8-second timer
    ///   --start-capture NAME     start the guided capture for this person
    private func applyDeveloperOptions() {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if let path = value("--test-image") {
            camera.testImage = URL(fileURLWithPath: path)
            permission = .authorized
            log.add(.info, "Using a test image instead of the camera: \(path)")
        }
        if let w = value("--open") { windowRequest = w }
        if let s = value("--lab-short-timer"), let t = Double(s) { labTimeout = t; labShortTimer = true }
        if let name = value("--start-capture"), let p = store.people.first(where: { $0.name == name }) {
            windowRequest = "faces"
            startEnrollment(for: p.id, glasses: true, lighting: true)
        }
    }

    /// Adds photo files as samples of a person. Returns a short report.
    func addPhotos(_ urls: [URL], to personID: UUID, done: @escaping (String) -> Void) {
        let analyzer = processor.analyzer
        let snaps = store.people.map(PersonSnapshot.init)
        let threshold = Float(settings.threshold)
        camera.videoQueue.async {
            let results = urls.map { ($0, PhotoImporter.sample(from: $0, analyzer: analyzer, people: snaps, personID: personID, threshold: threshold)) }
            DispatchQueue.main.async {
                var added = 0
                var skipped: [String] = []
                for (url, r) in results {
                    switch r {
                    case .success(let s): if self.store.addSample(s, to: personID) { added += 1 } else { skipped.append("\(url.lastPathComponent): full") }
                    case .failure(let e): skipped.append("\(url.lastPathComponent): \(e.message)")
                    }
                }
                self.log.add(.info, "Added \(added) sample(s) from photos")
                done((["Added \(added) of \(urls.count) photo(s)."] + skipped).joined(separator: "\n"))
            }
        }
    }

    // MARK: Derived state

    var needsEnrollment: Bool {
        !settings.anyFaceCounts && store.people.filter(\.keepsUnlocked).allSatisfy { $0.samples.isEmpty }
    }
    var dryRun: Bool { labVisible && labDryRun }
    var isWatching: Bool { !userPaused }
    var timerConfig: PresenceConfig {
        if labVisible && labShortTimer {
            return PresenceConfig(absenceTimeout: labTimeout, warningDuration: min(settings.warningDuration, max(3, labTimeout / 2)))
        }
        return PresenceConfig(absenceTimeout: settings.absenceTimeout, warningDuration: settings.warningDuration)
    }

    var statusSymbol: String {
        switch tracker.phase {
        case .present: return "eye"
        case .away: return "eye.slash"
        case .warning: return "exclamationmark.triangle.fill"
        case .locked: return "lock.fill"
        case .paused: return "pause.circle"
        }
    }

    var statusText: String {
        switch tracker.phase {
        case .present: return "Watching — you're here"
        case .away(let since): return "Away \(Self.mmss(clock.timeIntervalSince(since))) of \(Self.mmss(tracker.config.absenceTimeout))"
        case .warning(_, let at): return "Locking in \(Self.mmss(max(0, at.timeIntervalSince(clock))))"
        case .locked: return dryRun ? "Would lock (dry run)" : "Locked"
        case .paused(let r): return r.rawValue
        }
    }

    static func mmss(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: User actions

    func setWatching(_ on: Bool) {
        userPaused = !on
        log.add(.info, on ? "Watching turned on" : "Watching paused")
        refreshState()
    }

    func lockNow() {
        log.add(.lock, "Locked from the menu")
        ScreenLocker.lock()
    }

    func imHere() {
        log.add(.info, "“I'm here” pressed — timer restarted")
        perform(tracker.confirmPresent(at: Date()))
    }

    func labStepFrame() {
        if !labPaused { labPaused = true }
        labWalkStep = nil
        processor.requestStep()
    }

    /// Adds the face in the Lab's current frame as a new sample of the owner.
    func labThatWasMe() {
        guard let f = labFrame?.primary, let e = f.embedding, let img = f.aligned else {
            labMessage = "No usable face in this frame."
            return
        }
        if (labFrame?.faces.count ?? 0) > 1 {
            labMessage = "More than one face in this frame — not saved."
            return
        }
        let sample = FaceSample(condition: "Added in Lab", embedding: e, thumbnail: FaceAnalyzer.jpeg(img))
        if store.addSample(sample, to: store.owner.id) {
            var note = "Saved this face as a new sample of \(store.owner.name)."
            if let q = f.quality, let p = QualityRules.problem(q) { note += " Note: \(p.lowercased())." }
            labMessage = note
            log.add(.info, "Sample added from the Lab")
        } else {
            labMessage = "\(store.owner.name) already has the maximum of \(Person.maxSamples) samples."
        }
    }

    // MARK: Enrolment

    func startEnrollment(for personID: UUID, glasses: Bool, lighting: Bool, quick: Bool = false) {
        guard let p = store.person(personID) else { return }
        let steps: [EnrollmentStep] = quick
            ? [EnrollmentStep(title: "One more sample", instruction: "Look at the camera.", condition: "Extra", pose: .straight, glasses: false, samplesNeeded: 1)]
            : EnrollmentPlan.steps(includeGlasses: glasses, includeLighting: lighting)
        enrollment = EnrollmentSession(personID: p.id, personName: p.name, steps: steps)
        log.add(.info, "Adding samples for \(p.name)")
        syncProcessor()
        refreshState()
    }

    func endEnrollment() {
        if let e = enrollment { log.add(.info, "Saved \(e.savedTotal) samples for \(e.personName)") }
        enrollment = nil
        syncProcessor()
        refreshState()
    }

    // MARK: Plumbing

    private func labVisibilityChanged() {
        if !labVisible {
            labPaused = false
            labWalkStep = nil
            labFrame = nil
            labMessage = nil
        }
        log.add(.info, labVisible ? "Lab opened" : "Lab closed — test settings off", toFile: false)
        applyTimerConfig()
        syncProcessor()
        refreshState()
    }

    private func labPausedChanged() {
        if !labPaused { labWalkStep = nil }
        syncProcessor()
    }

    private func applyTimerConfig() {
        let c = timerConfig
        if tracker.config != c {
            tracker.config = c
            perform(tracker.tick(at: Date()))
        }
    }

    private func syncProcessor() {
        var c = ProcessorConfig()
        c.people = store.people.map(PersonSnapshot.init)
        c.threshold = Float(settings.threshold)
        c.anyFaceCounts = settings.anyFaceCounts
        let fast = (labVisible && !labPaused) || enrollment != nil
        c.interval = fast ? 0.12 : settings.checkInterval
        c.wantFrameImage = labVisible || enrollment != nil
        processor.update(c)
    }

    /// Works out the pause reasons and whether the camera should run.
    private func refreshState() {
        let now = Date()
        setPause(.userPaused, userPaused, now)
        setPause(.notEnrolled, needsEnrollment, now)
        setPause(.enrolling, enrollment != nil, now)
        setPause(.noPermission, permission != .authorized, now)
        setPause(.screenLocked, screenLocked, now)
        setPause(.asleep, asleep || displayAsleep, now)

        let guarding = !userPaused && !needsEnrollment
        let want = permission == .authorized && !screenLocked && !asleep && !displayAsleep
            && (guarding || labVisible || enrollment != nil)
        if want != cameraWanted {
            cameraWanted = want
            if want {
                cameraStartedAt = now
                lastFrameAt = nil
                camera.start(deviceID: settings.cameraID.isEmpty ? nil : settings.cameraID)
            } else {
                camera.stop()
                setPause(.cameraUnavailable, false, now)
            }
        } else if want, !settings.cameraID.isEmpty {
            camera.start(deviceID: settings.cameraID)   // no-op unless the chosen camera changed
        }
    }

    private func setPause(_ r: PauseReason, _ on: Bool, _ now: Date) {
        if on, !pauses.contains(r) {
            pauses.insert(r)
            perform(tracker.pause(r, at: now))
            log.add(.system, "Paused: \(r.rawValue)", toFile: r != .enrolling)
        } else if !on, pauses.contains(r) {
            pauses.remove(r)
            perform(tracker.resume(r, at: now))
            log.add(.system, "Resumed: \(r.rawValue) no longer applies", toFile: r != .enrolling)
        }
    }

    private func cameraStateChanged(_ running: Bool, _ detail: String) {
        cameraRunning = running
        cameraDetail = detail
        if !running, cameraWanted, detail != "Camera off" {
            log.add(.error, "Camera problem: \(detail)")
            setPause(.cameraUnavailable, true, Date())
        }
    }

    private func systemEvent(_ e: SystemWatcher.Event) {
        switch e {
        case .screenLocked: screenLocked = true
        case .screenUnlocked: screenLocked = false
        case .willSleep: asleep = true
        case .didWake: asleep = false
        case .displaySlept: displayAsleep = true
        case .displayWoke: displayAsleep = false
        }
        refreshState()
    }

    private func tick() {
        let now = Date()
        clock = now
        // No frames for a while: the camera is gone (unplugged, lid closed, used elsewhere). Don't lock for that.
        if cameraWanted, let started = cameraStartedAt, now.timeIntervalSince(lastFrameAt ?? started) > 6,
           !pauses.contains(.cameraUnavailable) {
            log.add(.error, "No camera frames for 6 s — pausing the timer")
            setPause(.cameraUnavailable, true, now)
        }
        // The lock call ran but the screen never locked: start over rather than staying stuck.
        if case .locked(let at) = tracker.phase, !screenLocked, now.timeIntervalSince(at) > 20 {
            log.add(.error, "The screen didn't lock — starting the timer again")
            tracker.restart(at: now)
        }
        perform(tracker.tick(at: now))
    }

    private func handle(_ a: FrameAnalysis) {
        lastFrameAt = a.time
        if pauses.contains(.cameraUnavailable) { setPause(.cameraUnavailable, false, a.time) }
        latest = a
        if labVisible, !labPaused || a.isStep { labFrame = a }
        if let e = enrollment {
            e.consume(a, store: store, threshold: Float(settings.threshold))
        }

        let name = a.faces.first(where: \.isTrusted)?.match?.match?.name
        if a.present != lastPresent || name != lastSeenName {
            if !tracker.isPaused {
                log.add(a.present ? .seen : .away, a.present ? "Seen: \(a.reason)" : "Not seen: \(a.reason)", toFile: false)
            }
            lastPresent = a.present
            lastSeenName = name
        }
        perform(tracker.observe(present: a.present, at: a.time))
    }

    private func perform(_ actions: [PresenceAction]) {
        for action in actions {
            switch action {
            case .showWarning(let lockAt):
                warningLockAt = lockAt
                let left = Int(lockAt.timeIntervalSinceNow.rounded())
                log.add(.warning, "Nobody trusted in view — locking in \(left) s\(dryRun ? " (dry run)" : "")")
                if settings.playSound { NSSound(named: "Ping")?.play() }
                WarningPanel.shared.show(lockAt: lockAt, total: lockAt.timeIntervalSinceNow, dryRun: dryRun,
                                         onHere: { [weak self] in self?.imHere() },
                                         onLockNow: { [weak self] in self?.lockNow() })
            case .hideWarning:
                warningLockAt = nil
                WarningPanel.shared.hide()
            case .lock:
                let away = Int(Date().timeIntervalSince(tracker.lastSeen).rounded())
                if dryRun {
                    lastAction = (Date(), "Would lock now — dry run")
                    log.add(.lock, "Would lock now after \(away) s away (dry run in the Lab)")
                    tracker.restart(at: Date())
                } else {
                    lastAction = (Date(), "Locked the Mac")
                    let how = ScreenLocker.lock()
                    log.add(.lock, "Locked the Mac after \(away) s away (\(how))")
                }
            }
        }
    }
}

/// A guided capture of one person's face, step by step.
@MainActor
final class EnrollmentSession: ObservableObject, Identifiable {
    let id = UUID()
    let personID: UUID
    let personName: String
    let steps: [EnrollmentStep]

    @Published private(set) var index = 0
    @Published private(set) var capturedInStep = 0
    @Published private(set) var savedTotal = 0
    @Published private(set) var feedback = "Get ready…"
    @Published private(set) var feedbackOK = false
    @Published private(set) var frame: FrameAnalysis?
    @Published private(set) var readyAt: Date
    @Published private(set) var lastThumb: CGImage?
    @Published private(set) var finished = false
    private var lastCapture = Date.distantPast

    init(personID: UUID, personName: String, steps: [EnrollmentStep]) {
        self.personID = personID
        self.personName = personName
        self.steps = steps
        readyAt = Date().addingTimeInterval(2.5)
    }

    var step: EnrollmentStep? { index < steps.count ? steps[index] : nil }

    func skip() { advance(at: Date()) }

    func back() {
        guard index > 0 else { return }
        index -= 1
        capturedInStep = 0
        finished = false
        readyAt = Date().addingTimeInterval(2)
    }

    func consume(_ a: FrameAnalysis, store: FaceStore, threshold: Float) {
        frame = a
        guard let step, !finished else { return }
        let now = a.time
        func say(_ s: String, ok: Bool = false) { feedback = s; feedbackOK = ok }

        if now < readyAt { return say("Get ready… \(Int(readyAt.timeIntervalSince(now).rounded(.up)))") }
        if a.modelMissing { return say("The face model is missing — see the Lab") }
        guard let f = a.primary else { return say("No face in view") }
        guard let q = f.quality else { return say("Face found, but it couldn't be lined up") }
        if let p = QualityRules.problem(q) { return say(p) }
        if let p = step.poseProblem(yaw: f.yaw, pitch: f.pitch) { return say(p) }
        guard let e = f.embedding, let img = f.aligned else { return say("Couldn't read this face") }
        if let m = f.match?.match, m.personID != personID {
            return say("This looks like \(m.name). Make sure only \(personName) is in view.")
        }
        if now.timeIntervalSince(lastCapture) < 0.7 { return say("Good — hold it…", ok: true) }

        let sample = FaceSample(condition: step.condition, embedding: e, thumbnail: FaceAnalyzer.jpeg(img))
        guard store.addSample(sample, to: personID) else {
            finished = true
            return say("\(personName) has the maximum of \(Person.maxSamples) samples")
        }
        lastCapture = now
        capturedInStep += 1
        savedTotal += 1
        lastThumb = img
        say("Saved \(capturedInStep) of \(step.samplesNeeded)", ok: true)
        if capturedInStep >= step.samplesNeeded { advance(at: now) }
    }

    private func advance(at now: Date) {
        let previous = step
        index += 1
        capturedInStep = 0
        if index >= steps.count {
            finished = true
            feedback = "All done"
            feedbackOK = true
            return
        }
        // More time when the next step means putting on glasses or changing the light.
        let next = steps[index]
        let bigChange = next.glasses != previous?.glasses || next.condition == "Other light"
        readyAt = now.addingTimeInterval(bigChange ? 6 : 2.5)
        feedback = "Get ready…"
        feedbackOK = false
    }
}

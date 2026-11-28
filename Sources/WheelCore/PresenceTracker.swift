import Foundation

public enum PauseReason: String, Sendable, Equatable {
    case userPaused = "Paused by you"
    case screenLocked = "Screen is locked"
    case asleep = "Mac is asleep"
    case cameraUnavailable = "Camera unavailable"
    case notEnrolled = "Add your face first"
    case enrolling = "Adding faces"
    case noPermission = "No camera permission"
}

public enum PresencePhase: Sendable, Equatable {
    case present
    case away(since: Date)
    case warning(since: Date, lockAt: Date)
    case locked(at: Date)
    case paused(PauseReason)
}

public enum PresenceAction: Sendable, Equatable {
    case showWarning(lockAt: Date)
    case hideWarning
    case lock
}

public struct PresenceConfig: Sendable, Equatable {
    /// Lock once nobody trusted has been seen for this long.
    public var absenceTimeout: TimeInterval
    /// The warning shows for the last part of the timeout, so the total stays `absenceTimeout`.
    public var warningDuration: TimeInterval

    public init(absenceTimeout: TimeInterval = 120, warningDuration: TimeInterval = 15) {
        self.absenceTimeout = absenceTimeout
        self.warningDuration = warningDuration
    }

    var warningStart: TimeInterval { max(0, absenceTimeout - warningDuration) }
}

/// The away timer. It has no clock of its own: every call passes the current time,
/// and it returns what the app should do. This keeps it simple to check and to step through.
public struct PresenceTracker: Sendable {
    public var config: PresenceConfig
    public private(set) var phase: PresencePhase = .present
    /// The last time a trusted face was seen, or the timer was (re)started.
    public private(set) var lastSeen: Date
    private var lastObservationPresent = true
    /// Latest time seen. A camera frame can be taken just before a timer tick but arrive just after it;
    /// never letting time go backwards stops the warning from flickering off and on.
    private var latest: Date
    private var pauseOrder: [PauseReason] = []

    public init(config: PresenceConfig = PresenceConfig(), now: Date) {
        self.config = config
        self.lastSeen = now
        self.latest = now
    }

    private mutating func monotonic(_ t: Date) -> Date {
        if t > latest { latest = t }
        return latest
    }

    public var isPaused: Bool { !pauseOrder.isEmpty }
    public var activePauses: [PauseReason] { pauseOrder }

    public func awayDuration(at now: Date) -> TimeInterval {
        if case .present = phase { return 0 }
        if case .paused = phase { return 0 }
        return max(0, now.timeIntervalSince(lastSeen))
    }

    /// A processed camera frame: was a trusted face in it?
    public mutating func observe(present: Bool, at time: Date) -> [PresenceAction] {
        let now = monotonic(time)
        if isPaused { return [] }
        if present {
            lastSeen = now
            lastObservationPresent = true
            let wasWarning = isWarning
            phase = .present
            return wasWarning ? [.hideWarning] : []
        }
        lastObservationPresent = false
        return evaluate(at: now)
    }

    /// Called regularly (about twice a second) so the timer moves even without new frames.
    public mutating func tick(at time: Date) -> [PresenceAction] {
        let now = monotonic(time)
        if isPaused { return [] }
        return evaluate(at: now)
    }

    /// "I'm here": the person is at the Mac even if the camera didn't recognise them.
    public mutating func confirmPresent(at time: Date) -> [PresenceAction] {
        let now = monotonic(time)
        let wasWarning = isWarning
        lastSeen = now
        lastObservationPresent = true
        if !isPaused { phase = .present }
        return wasWarning ? [.hideWarning] : []
    }

    public mutating func pause(_ reason: PauseReason, at now: Date) -> [PresenceAction] {
        let wasWarning = isWarning
        if !pauseOrder.contains(reason) { pauseOrder.append(reason) }
        phase = .paused(pauseOrder[0])
        return wasWarning ? [.hideWarning] : []
    }

    /// Lifting the last pause starts a fresh timeout, so you're never locked the moment you come back.
    public mutating func resume(_ reason: PauseReason, at time: Date) -> [PresenceAction] {
        let now = monotonic(time)
        pauseOrder.removeAll { $0 == reason }
        if let first = pauseOrder.first {
            phase = .paused(first)
            return []
        }
        lastSeen = now
        lastObservationPresent = true
        phase = .present
        return []
    }

    /// After a dry-run "lock", start over as if just seen.
    public mutating func restart(at time: Date) {
        let now = monotonic(time)
        lastSeen = now
        lastObservationPresent = true
        if !isPaused { phase = .present }
    }

    private var isWarning: Bool {
        if case .warning = phase { return true }
        return false
    }

    private mutating func evaluate(at now: Date) -> [PresenceAction] {
        if case .locked = phase { return [] }
        let away = now.timeIntervalSince(lastSeen)
        if away >= config.absenceTimeout {
            let wasWarning = isWarning
            phase = .locked(at: now)
            return wasWarning ? [.hideWarning, .lock] : [.lock]
        }
        if away >= config.warningStart {
            let lockAt = lastSeen.addingTimeInterval(config.absenceTimeout)
            if case .warning(_, let at) = phase, at == lockAt { return [] }
            phase = .warning(since: lastSeen, lockAt: lockAt)
            return [.showWarning(lockAt: lockAt)]
        }
        let wasWarning = isWarning   // can happen when the timeout is made longer during a warning
        phase = lastObservationPresent ? .present : .away(since: lastSeen)
        return wasWarning ? [.hideWarning] : []
    }
}

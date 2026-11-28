import AppKit
import Foundation
import ServiceManagement

/// Locking the screen. macOS has no public API for it, so this uses the same private call as
/// the Lock Screen menu item, and falls back to sleeping the display.
enum ScreenLocker {
    @discardableResult
    static func lock() -> String {
        if let h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
           let sym = dlsym(h, "SACLockScreenImmediate") {
            typealias LockFn = @convention(c) () -> Int32
            _ = unsafeBitCast(sym, to: LockFn.self)()
            return "SACLockScreenImmediate"
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
        return "pmset displaysleepnow (locks only if a password is required immediately)"
    }
}

/// Tells the app when the screen locks or unlocks and when the Mac or display sleeps.
final class SystemWatcher {
    enum Event { case screenLocked, screenUnlocked, willSleep, didWake, displaySlept, displayWoke }
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    init(_ handler: @escaping (Event) -> Void) {
        let dnc = DistributedNotificationCenter.default()
        let ws = NSWorkspace.shared.notificationCenter
        func on(_ c: NotificationCenter, _ name: Notification.Name, _ e: Event) {
            tokens.append((c, c.addObserver(forName: name, object: nil, queue: .main) { _ in handler(e) }))
        }
        on(dnc, Notification.Name("com.apple.screenIsLocked"), .screenLocked)
        on(dnc, Notification.Name("com.apple.screenIsUnlocked"), .screenUnlocked)
        on(ws, NSWorkspace.willSleepNotification, .willSleep)
        on(ws, NSWorkspace.didWakeNotification, .didWake)
        on(ws, NSWorkspace.screensDidSleepNotification, .displaySlept)
        on(ws, NSWorkspace.screensDidWakeNotification, .displayWoke)
    }

    deinit { for (c, t) in tokens { c.removeObserver(t) } }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

enum AppPaths {
    /// BTW_DATA_DIR points the app at another folder, so tests never touch your real faces.
    static let support: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = ProcessInfo.processInfo.environment["BTW_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? base.appendingPathComponent("BehindTheWheel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return dir
    }()
    static var faces: URL { support.appendingPathComponent("faces.json") }
    static let log: URL = {
        if ProcessInfo.processInfo.environment["BTW_DATA_DIR"] != nil { return support.appendingPathComponent("BehindTheWheel.log") }
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("BehindTheWheel.log")
    }()
}

/// Decides which camera frames to analyse, and analyses them on the camera's queue.
final class FrameProcessor {
    let analyzer = FaceAnalyzer()
    private let lock = NSLock()
    private var config = ProcessorConfig()
    private var stepRequested = false
    private var lastProcessed = Date.distantPast
    private var index = 0
    /// Called on the main queue with each analysed frame.
    var onResult: ((FrameAnalysis) -> Void)?

    func update(_ c: ProcessorConfig) { lock.lock(); config = c; lock.unlock() }
    func requestStep() { lock.lock(); stepRequested = true; lock.unlock() }

    /// Called on the camera queue for every frame.
    func handle(_ pb: CVPixelBuffer, at time: Date) {
        lock.lock()
        let c = config
        let step = stepRequested
        let due = step || time.timeIntervalSince(lastProcessed) >= c.interval
        if due { stepRequested = false; lastProcessed = time; index += 1 }
        let i = index
        lock.unlock()
        guard due else { return }
        var a = analyzer.analyze(pb, config: c, index: i, time: time)
        a.isStep = step
        DispatchQueue.main.async { self.onResult?(a) }
    }
}

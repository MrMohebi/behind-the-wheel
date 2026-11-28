import Combine
import Foundation
import WheelCore

/// Settings, kept in UserDefaults.
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var absenceTimeout: Double { didSet { d.set(absenceTimeout, forKey: "absenceTimeout") } }
    @Published var warningDuration: Double { didSet { d.set(warningDuration, forKey: "warningDuration") } }
    @Published var checkInterval: Double { didSet { d.set(checkInterval, forKey: "checkInterval") } }
    @Published var threshold: Double { didSet { d.set(threshold, forKey: "threshold") } }
    @Published var anyFaceCounts: Bool { didSet { d.set(anyFaceCounts, forKey: "anyFaceCounts") } }
    @Published var cameraID: String { didSet { d.set(cameraID, forKey: "cameraID") } }
    @Published var playSound: Bool { didSet { d.set(playSound, forKey: "playSound") } }

    init() {
        d.register(defaults: ["absenceTimeout": 120.0, "warningDuration": 15.0, "checkInterval": 1.0,
                              "threshold": 0.40, "anyFaceCounts": false, "cameraID": "", "playSound": true])
        absenceTimeout = d.double(forKey: "absenceTimeout")
        warningDuration = d.double(forKey: "warningDuration")
        checkInterval = d.double(forKey: "checkInterval")
        threshold = d.double(forKey: "threshold")
        anyFaceCounts = d.bool(forKey: "anyFaceCounts")
        cameraID = d.string(forKey: "cameraID") ?? ""
        playSound = d.bool(forKey: "playSound")
    }
}

/// The saved people and their face samples, in ~/Library/Application Support/BehindTheWheel/faces.json.
final class FaceStore: ObservableObject {
    @Published private(set) var people: [Person] = []
    @Published var lastError: String?

    init() {
        load()
        if !people.contains(where: \.isOwner) {
            people.insert(Person(name: "Me", isOwner: true), at: 0)
            save()
        }
    }

    var owner: Person { people.first(where: \.isOwner)! }
    var canAddPerson: Bool { people.count < Person.maxPeople }

    func person(_ id: UUID) -> Person? { people.first { $0.id == id } }

    @discardableResult
    func addPerson(name: String) -> Person? {
        guard canAddPerson else { return nil }
        let p = Person(name: name, isOwner: false)
        people.append(p)
        save()
        return p
    }

    func remove(_ id: UUID) {
        people.removeAll { $0.id == id && !$0.isOwner }
        save()
    }

    func update(_ id: UUID, _ change: (inout Person) -> Void) {
        guard let i = people.firstIndex(where: { $0.id == id }) else { return }
        change(&people[i])
        save()
    }

    /// Returns false when the person already has the maximum number of samples.
    @discardableResult
    func addSample(_ s: FaceSample, to id: UUID) -> Bool {
        guard let i = people.firstIndex(where: { $0.id == id }), people[i].samples.count < Person.maxSamples else { return false }
        people[i].samples.append(s)
        save()
        return true
    }

    func removeSample(_ sampleID: UUID, from id: UUID) {
        update(id) { $0.samples.removeAll { $0.id == sampleID } }
    }

    private func load() {
        guard let data = try? Data(contentsOf: AppPaths.faces) else { return }
        do {
            people = try JSONDecoder().decode([Person].self, from: data)
        } catch {
            lastError = "Couldn't read saved faces: \(error.localizedDescription)"
            // Keep the unreadable file instead of overwriting it.
            try? FileManager.default.moveItem(at: AppPaths.faces,
                                              to: AppPaths.support.appendingPathComponent("faces-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(people)
            try data.write(to: AppPaths.faces, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: AppPaths.faces.path)
        } catch {
            lastError = "Couldn't save faces: \(error.localizedDescription)"
        }
    }
}

struct LogEntry: Identifiable {
    enum Kind { case info, seen, away, warning, lock, system, error }
    let id = UUID()
    let time: Date
    let kind: Kind
    let message: String
}

/// What happened, newest first. Important events also go to ~/Library/Logs/BehindTheWheel.log.
final class EventLog: ObservableObject {
    @Published private(set) var entries: [LogEntry] = []
    private let file = AppPaths.log
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    func add(_ kind: LogEntry.Kind, _ message: String, toFile: Bool = true) {
        entries.insert(LogEntry(time: Date(), kind: kind, message: message), at: 0)
        if entries.count > 400 { entries.removeLast(entries.count - 400) }
        guard toFile else { return }
        let line = "\(formatter.string(from: Date()))  \(message)\n"
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }

    func clear() { entries.removeAll() }
}

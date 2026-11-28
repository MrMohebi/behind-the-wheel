import Foundation
import WheelCore

/// Turns a photo file into a face sample. The photo must show exactly one face.
enum PhotoImporter {
    static func sample(from url: URL, analyzer: FaceAnalyzer, people: [PersonSnapshot], personID: UUID, threshold: Float) -> Result<FaceSample, PhotoError> {
        guard let pb = CameraService.pixelBuffer(from: url) else { return .failure(.init("can't read the image")) }
        var c = ProcessorConfig()
        c.people = people
        c.threshold = threshold
        let a = analyzer.analyze(pb, config: c, index: 0, time: Date())
        if a.modelMissing { return .failure(.init("the face model is missing")) }
        guard let f = a.primary else { return .failure(.init("no face found")) }
        if a.faces.count > 1 { return .failure(.init("more than one face — use a photo of just this person")) }
        guard let e = f.embedding, let img = f.aligned else { return .failure(.init("the face couldn't be lined up")) }
        if let m = f.match?.match, m.personID != personID {
            return .failure(.init("this looks like \(m.name) (\(String(format: "%.2f", m.score)))"))
        }
        if let q = f.quality, q.eyeDistancePixels < QualityRules.minEyeDistance {
            return .failure(.init("the face is too small in this photo"))
        }
        return .success(FaceSample(condition: "Photo · \(url.deletingPathExtension().lastPathComponent)",
                                   embedding: e, thumbnail: FaceAnalyzer.jpeg(img)))
    }

    struct PhotoError: Error {
        let message: String
        init(_ m: String) { message = m }
    }

    /// `BehindTheWheel --add-photos "Name" a.jpg b.jpg`: adds photos to a person (created if needed;
    /// "Me" is you). Runs without the UI.
    static func runCLI(_ args: [String]) {
        guard let name = args.first, args.count > 1 else {
            print("usage: BehindTheWheel --add-photos NAME photo.jpg …")
            exit(2)
        }
        let store = FaceStore()
        let analyzer = FaceAnalyzer()
        if let e = analyzer.loadError { print(e); exit(1) }
        let person = store.people.first { $0.name == name || ($0.isOwner && name == "Me") } ?? store.addPerson(name: name)
        guard let person else { print("Already \(Person.maxPeople) people saved"); exit(1) }
        let threshold = Float(UserDefaults.standard.object(forKey: "threshold") as? Double ?? 0.4)
        for path in args.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let snaps = store.people.map(PersonSnapshot.init)
            switch sample(from: url, analyzer: analyzer, people: snaps, personID: person.id, threshold: threshold) {
            case .success(let s):
                print(store.addSample(s, to: person.id) ? "\(url.lastPathComponent): added to \(person.name)" : "\(url.lastPathComponent): \(person.name) is full")
            case .failure(let e):
                print("\(url.lastPathComponent): skipped — \(e.message)")
            }
        }
        print("Saved in \(AppPaths.faces.path)")
    }
}

import Foundation

public enum Embedding {
    public static let dimensions = 512

    public static func normalized(_ v: [Float]) -> [Float] {
        var sum: Float = 0
        for x in v { sum += x * x }
        let n = sum.squareRoot()
        guard n > 1e-12 else { return v }
        return v.map { $0 / n }
    }

    /// Cosine similarity of two L2-normalised vectors: 1 is identical, around 0 is unrelated.
    public static func similarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count else { return -1 }
        var s: Float = 0
        for i in 0..<a.count { s += a[i] * b[i] }
        return s
    }
}

/// One saved look of a person: the 512 numbers, plus a small picture of the aligned face.
public struct FaceSample: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var created: Date
    /// What the sample was taken with, such as "Glasses · look left".
    public var condition: String
    public var embedding: [Float]
    /// JPEG of the 112×112 aligned crop the model saw.
    public var thumbnail: Data?

    public init(id: UUID = UUID(), created: Date = Date(), condition: String, embedding: [Float], thumbnail: Data?) {
        self.id = id; self.created = created; self.condition = condition
        self.embedding = embedding; self.thumbnail = thumbnail
    }
}

public struct Person: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var isOwner: Bool
    /// When true, seeing this person resets the away timer.
    public var keepsUnlocked: Bool
    public var samples: [FaceSample]

    public init(id: UUID = UUID(), name: String, isOwner: Bool, keepsUnlocked: Bool = true, samples: [FaceSample] = []) {
        self.id = id; self.name = name; self.isOwner = isOwner
        self.keepsUnlocked = keepsUnlocked; self.samples = samples
    }

    public static let maxPeople = 6
    public static let maxSamples = 80
}

/// What the matcher needs from a person, copied so it can be used off the main thread.
public struct PersonSnapshot: Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var keepsUnlocked: Bool
    public var embeddings: [[Float]]
    public var conditions: [String]

    public init(_ p: Person) {
        id = p.id; name = p.name; keepsUnlocked = p.keepsUnlocked
        embeddings = p.samples.map(\.embedding); conditions = p.samples.map(\.condition)
    }
}

public struct PersonScore: Sendable, Equatable {
    public var personID: UUID
    public var name: String
    public var keepsUnlocked: Bool
    /// Best similarity over all of the person's samples.
    public var score: Float
    /// The condition of the sample that matched best.
    public var bestCondition: String?
}

public struct MatchResult: Sendable, Equatable {
    /// Every enrolled person with samples, best score first.
    public var scores: [PersonScore]
    public var threshold: Float

    /// The recognised person, if the best score reaches the threshold.
    public var match: PersonScore? {
        guard let top = scores.first, top.score >= threshold else { return nil }
        return top
    }
}

public enum Matcher {
    public static func match(_ embedding: [Float], against people: [PersonSnapshot], threshold: Float) -> MatchResult {
        var scores: [PersonScore] = []
        for p in people where !p.embeddings.isEmpty {
            var best: Float = -1
            var bestIndex = 0
            for (i, e) in p.embeddings.enumerated() {
                let s = Embedding.similarity(embedding, e)
                if s > best { best = s; bestIndex = i }
            }
            scores.append(PersonScore(personID: p.id, name: p.name, keepsUnlocked: p.keepsUnlocked,
                                      score: best, bestCondition: p.conditions[bestIndex]))
        }
        scores.sort { $0.score > $1.score }
        return MatchResult(scores: scores, threshold: threshold)
    }
}

/// How well the saved samples tell people apart; shown in the Lab to help pick a threshold.
public struct SampleAnalysis: Sendable, Equatable {
    public struct Weakest: Sendable, Equatable {
        public var condition: String
        /// Similarity of this sample to the closest other sample of the same person.
        public var score: Float
    }

    /// Lowest "closest other sample" score among the owner's samples: the condition least like the rest.
    public var ownerWeakest: Weakest?
    /// Median of the owner's "closest other sample" scores.
    public var ownerTypical: Float?
    /// Highest similarity between any owner sample and any sample of someone else.
    public var closestOther: (name: String, score: Float)?
    public var suggestedThreshold: Float?

    public static func == (l: SampleAnalysis, r: SampleAnalysis) -> Bool {
        l.ownerWeakest == r.ownerWeakest && l.ownerTypical == r.ownerTypical
            && l.closestOther?.name == r.closestOther?.name && l.closestOther?.score == r.closestOther?.score
            && l.suggestedThreshold == r.suggestedThreshold
    }

    public static func analyse(_ people: [Person]) -> SampleAnalysis {
        var result = SampleAnalysis()
        guard let owner = people.first(where: \.isOwner), owner.samples.count >= 2 else { return result }
        var nearest: [(String, Float)] = []
        for (i, s) in owner.samples.enumerated() {
            var best: Float = -1
            for (j, t) in owner.samples.enumerated() where i != j {
                best = max(best, Embedding.similarity(s.embedding, t.embedding))
            }
            nearest.append((s.condition, best))
        }
        if let w = nearest.min(by: { $0.1 < $1.1 }) { result.ownerWeakest = Weakest(condition: w.0, score: w.1) }
        let sorted = nearest.map(\.1).sorted()
        result.ownerTypical = sorted[sorted.count / 2]

        for other in people where other.id != owner.id {
            for s in owner.samples {
                for t in other.samples {
                    let v = Embedding.similarity(s.embedding, t.embedding)
                    if v > (result.closestOther?.score ?? -2) { result.closestOther = (other.name, v) }
                }
            }
        }

        // Halfway between the closest other person and the owner's weakest sample, kept in a sane range.
        // With nobody else enrolled, assume strangers score about 0.2 (typical for this model).
        let low = max(result.closestOther?.score ?? 0.2, 0.2)
        let high = result.ownerWeakest?.score ?? 0.6
        let mid = high > low ? (low + high) / 2 : low + 0.05
        result.suggestedThreshold = min(max(mid, 0.25), 0.7)
        return result
    }
}

import SwiftUI
import WheelCore

enum LabStep: Int, CaseIterable {
    case capture, detect, align, embed, match, decide, timer, action
    static var count: Int { allCases.count }

    var title: String {
        switch self {
        case .capture: return "Camera frame"
        case .detect: return "Find faces"
        case .align: return "Line up the face"
        case .embed: return "Face → 512 numbers"
        case .match: return "Compare with saved faces"
        case .decide: return "Decide: are you here?"
        case .timer: return "Away timer"
        case .action: return "Warning and lock"
        }
    }

    var explanation: String {
        switch self {
        case .capture:
            return "The camera sends about 15 pictures a second. The app analyses one every few moments (the “check every” setting; faster while the Lab is live). Pictures are never saved or sent anywhere."
        case .detect:
            return "Apple's Vision framework finds every face and its landmark points. The app keeps five of them — both eyes, the nose tip and the two mouth corners — shown as cyan dots. It also reads the head angle and Apple's quality score."
        case .align:
            return "The five points are moved onto fixed positions in a 112×112 picture by rotating, scaling and shifting the image. The recognition model was trained on faces lined up exactly like this, so good alignment matters a lot."
        case .embed:
            return "AuraFace, an open-source ArcFace-style ResNet-100 (Apache-2.0), turns the lined-up face into 512 numbers. Pictures of the same person give similar numbers, with or without glasses, in different light. It runs on the Mac's Neural Engine."
        case .match:
            return "Those numbers are compared with every saved sample of every person (cosine similarity: 1 means identical, around 0 means unrelated). A person's score is their best-matching sample. At or above the threshold line means recognised."
        case .decide:
            return "You count as present if a person who keeps the Mac unlocked is recognised — or any face, if that setting is on. Strangers and unrecognised faces don't count."
        case .timer:
            return "Every “present” frame resets the timer. When nobody trusted has been seen for the whole timeout, the Mac locks. The timer pauses while the screen is locked, the Mac sleeps or the camera is unavailable."
        case .action:
            return "During the last seconds a warning appears at the top of the screen: look at the camera or press “I'm here” to stay unlocked. Then the screen locks. In the Lab with dry run on, it only logs “would lock”."
        }
    }
}

struct StepsColumn: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Pipeline").font(.title3.weight(.semibold))
                    if model.labPaused, model.labWalkStep == nil {
                        Text("Paused. Press “Walk through steps” to go through this frame one step at a time.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(LabStep.allCases, id: \.self) { step in
                        StepCard(step: step, focus: model.labWalkStep) { content(step) }
                            .id(step)
                    }
                }
            }
            .onChange(of: model.labWalkStep) { _, s in
                if let s, let step = LabStep(rawValue: s) { withAnimation { proxy.scrollTo(step, anchor: .center) } }
            }
        }
    }

    private var frame: FrameAnalysis? { model.labFrame }

    @ViewBuilder
    private func content(_ step: LabStep) -> some View {
        switch step {
        case .capture: CaptureDetail(frame: frame)
        case .detect: DetectDetail(frame: frame)
        case .align: AlignDetail(frame: frame)
        case .embed: EmbedDetail(frame: frame)
        case .match: MatchDetail(frame: frame)
        case .decide: DecideDetail(frame: frame)
        case .timer: TimerDetail()
        case .action: ActionDetail()
        }
    }
}

private struct StepCard<Content: View>: View {
    let step: LabStep
    let focus: Int?
    @ViewBuilder let content: () -> Content

    var body: some View {
        let focused = focus == step.rawValue
        let dimmed = focus != nil && !focused
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("\(step.rawValue + 1)")
                    .font(.caption.weight(.bold))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(focused ? Color.accentColor : Color.secondary.opacity(0.25)))
                    .foregroundStyle(focused ? .white : .primary)
                Text(step.title).font(.headline)
                Spacer()
            }
            content()
            if focused {
                Text(step.explanation)
                    .font(.callout)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(focused ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: focused ? 2 : 1))
        .opacity(dimmed ? 0.45 : 1)
        .help(step.explanation)
    }
}

private func ms(_ v: Double) -> String { String(format: "%.1f ms", v) }
private func deg(_ r: Double?) -> String { r.map { String(format: "%.0f°", $0 * 180 / .pi) } ?? "–" }

private struct Line: View {
    let label: String
    let value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.callout)
    }
}

private struct Waiting: View {
    var body: some View { Text("No frame yet").font(.callout).foregroundStyle(.secondary) }
}

private struct CaptureDetail: View {
    let frame: FrameAnalysis?
    var body: some View {
        if let f = frame {
            Line(label: "Frame", value: "#\(f.index) · \(Int(f.imageSize.width))×\(Int(f.imageSize.height))")
            Line(label: "Brightness", value: "\(Int(f.frameBrightness * 100))%")
            Line(label: "Analysed every", value: f.interval < 1 ? String(format: "%.2f s", f.interval) : String(format: "%.0f s", f.interval))
            Line(label: "Whole pipeline", value: ms(f.ms.total))
        } else { Waiting() }
    }
}

private struct DetectDetail: View {
    let frame: FrameAnalysis?
    var body: some View {
        if let f = frame {
            Line(label: "Faces found", value: "\(f.faces.count)")
            if let p = f.primary {
                Line(label: "Between the eyes", value: String(format: "%.0f px", p.five?.eyeDistance ?? 0))
                Line(label: "Turn · tilt · lean", value: "\(deg(p.yaw)) · \(deg(p.pitch)) · \(deg(p.roll))")
                Line(label: "Apple quality", value: p.captureQuality.map { String(format: "%.2f", $0) } ?? "–")
            }
            Line(label: "Time", value: ms(f.ms.detect))
        } else { Waiting() }
    }
}

private struct AlignDetail: View {
    let frame: FrameAnalysis?
    var body: some View {
        if let f = frame, let p = f.primary {
            HStack(alignment: .top, spacing: 12) {
                if let img = p.aligned {
                    Image(decorative: img, scale: 1).resizable().interpolation(.high)
                        .frame(width: 112, height: 112).clipShape(RoundedRectangle(cornerRadius: 6))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Line(label: "Sharpness", value: String(format: "%.0f", p.sharpness))
                    Line(label: "Brightness", value: "\(Int(p.brightness * 100))%")
                    Line(label: "Time", value: ms(f.ms.align))
                    if let q = p.quality {
                        if let problem = QualityRules.problem(q) {
                            Text("Not good enough to save as a sample: \(problem.lowercased())").font(.caption).foregroundStyle(.orange)
                        } else {
                            Text("Good enough to save as a sample").font(.caption).foregroundStyle(.green)
                        }
                    }
                }
            }
        } else if frame != nil {
            Text("No face to line up").font(.callout).foregroundStyle(.secondary)
        } else { Waiting() }
    }
}

private struct EmbedDetail: View {
    let frame: FrameAnalysis?
    var body: some View {
        if let f = frame, let e = f.primary?.embedding {
            EmbeddingStrip(values: e)
            Text("First 128 of 512 values: orange positive, blue negative").font(.caption2).foregroundStyle(.secondary)
            Line(label: "Time", value: ms(f.ms.embed))
        } else if frame?.modelMissing == true {
            Text("The face model is missing. Run scripts/fetch-model.sh and rebuild.").font(.callout).foregroundStyle(.orange)
        } else if frame != nil {
            Text("No face to read").font(.callout).foregroundStyle(.secondary)
        } else { Waiting() }
    }
}

private struct MatchDetail: View {
    let frame: FrameAnalysis?
    var body: some View {
        if let f = frame, let m = f.primary?.match {
            if m.scores.isEmpty {
                Text("No faces saved yet — add yours in the Faces window.").font(.callout).foregroundStyle(.orange)
            }
            ForEach(m.scores, id: \.personID) { s in
                ScoreBar(name: s.name, score: s.score, threshold: m.threshold,
                         detail: s.bestCondition.map { "closest sample: \($0)" }, trusted: s.keepsUnlocked)
            }
            Line(label: "Threshold", value: String(format: "%.2f", m.threshold))
            if f.faces.count > 1 {
                Text("Showing the largest face. Other faces: " + f.faces.dropFirst().map(\.label).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if frame != nil {
            Text("Nothing to compare").font(.callout).foregroundStyle(.secondary)
        } else { Waiting() }
    }
}

private struct DecideDetail: View {
    let frame: FrameAnalysis?
    var body: some View {
        if let f = frame {
            Label(f.present ? "Present" : "Not present", systemImage: f.present ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(f.present ? .green : .orange)
                .font(.headline)
            Text(f.reason).font(.callout)
        } else { Waiting() }
    }
}

private struct TimerDetail: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        let cfg = model.tracker.config
        let away = model.tracker.awayDuration(at: model.clock)
        let warnFrom = max(0, cfg.absenceTimeout - cfg.warningDuration)
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: min(away, cfg.absenceTimeout), total: cfg.absenceTimeout)
                .tint(away >= warnFrom && away > 0 ? .orange : .accentColor)
            Line(label: "Away", value: "\(AppModel.mmss(away)) of \(AppModel.mmss(cfg.absenceTimeout))")
            Line(label: "Warning from", value: AppModel.mmss(warnFrom))
            Line(label: "State", value: model.statusText)
            if model.labVisible && model.labShortTimer {
                Text("Using the Lab's short timer").font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

private struct ActionDetail: View {
    @EnvironmentObject var model: AppModel
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()
    var body: some View {
        if let at = model.warningLockAt {
            Label("Warning showing — locks at \(Self.time.string(from: at))", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else {
            Text("No warning").font(.callout).foregroundStyle(.secondary)
        }
        if let last = model.lastAction {
            Line(label: "Last action", value: "\(last.text) at \(Self.time.string(from: last.time))")
        }
        Line(label: "Dry run", value: model.dryRun ? "On — won't really lock" : "Off — will really lock")
    }
}

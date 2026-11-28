import SwiftUI
import WheelCore

/// See the app work: the live camera, each step of the pipeline with its numbers, the timer and the log.
struct LabView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var log: EventLog

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                LabHeader()
                CameraFrameView(analysis: model.labFrame, mirror: model.labMirror)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .topLeading) {
                        if model.labPaused {
                            Label("Paused — frame #\(model.labFrame?.index ?? 0)", systemImage: "pause.fill")
                                .padding(6).background(.ultraThinMaterial, in: Capsule()).padding(10)
                        }
                    }
                LabControls()
                LabTestPanel()
                LogList(entries: log.entries) { log.clear() }
                    .frame(minHeight: 140)
            }
            .frame(minWidth: 560)

            StepsColumn()
                .frame(width: 430)
        }
        .padding(16)
        .frame(minWidth: 1040, minHeight: 760)
        .onAppear { model.labVisible = true }
        .onDisappear { model.labVisible = false }
    }
}

private struct LabHeader: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.statusSymbol).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.statusText).font(.title3.weight(.semibold))
                Text(model.cameraRunning ? "Camera: \(model.cameraDetail)" : "Camera off — \(model.cameraDetail)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let e = model.modelError {
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
            }
        }
    }
}

private struct LabControls: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Picker("", selection: $model.labPaused) {
                Label("Live", systemImage: "play.fill").tag(false)
                Label("Paused", systemImage: "pause.fill").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)

            Button { model.labStepFrame() } label: { Label("Next frame", systemImage: "forward.frame") }
                .help("Pause and take exactly one new frame through the pipeline")

            if model.labPaused {
                if let s = model.labWalkStep {
                    Button { model.labWalkStep = s + 1 < LabStep.count ? s + 1 : nil } label: {
                        Label(s + 1 < LabStep.count ? "Next step (\(s + 2)/\(LabStep.count))" : "Finish walkthrough",
                              systemImage: "arrow.down.circle")
                    }
                    .keyboardShortcut(.space, modifiers: [])
                } else {
                    Button { model.labWalkStep = 0 } label: { Label("Walk through steps", systemImage: "list.number") }
                        .help("Go through this frame one step at a time, with an explanation of each")
                }
            }
            Spacer()
            Toggle("Mirror", isOn: $model.labMirror).toggleStyle(.checkbox)
        }
    }
}

private struct LabTestPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 18) {
                    Toggle("Dry run — don't really lock", isOn: $model.labDryRun)
                    Toggle("Short timer", isOn: $model.labShortTimer)
                    if model.labShortTimer {
                        Slider(value: Binding(get: { model.labTimeout }, set: { model.labTimeout = $0.rounded() }), in: 5...60).frame(width: 140)
                        Text("\(Int(model.labTimeout)) s").monospacedDigit()
                    }
                }
                HStack {
                    Text("Match threshold")
                    Slider(value: Binding(get: { settings.threshold }, set: { settings.threshold = ($0 * 100).rounded() / 100 }), in: 0.2...0.8).frame(width: 200)
                    Text(String(format: "%.2f", settings.threshold)).monospacedDigit()
                    Spacer()
                    Button { model.labThatWasMe() } label: { Label("That was me — save this face", systemImage: "person.crop.circle.badge.plus") }
                        .help("Not recognised although it's you? Save the face in this frame as a new sample.")
                }
                if let m = model.labMessage {
                    Text(m).font(.caption).foregroundStyle(.secondary)
                }
                Text("Dry run and the short timer only apply while the Lab is open. The threshold is the real setting.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(4)
        } label: {
            Text("Test settings")
        }
    }
}

struct LogList: View {
    let entries: [LogEntry]
    let onClear: () -> Void
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Event log").font(.headline)
                Spacer()
                Button("Clear", action: onClear).buttonStyle(.link)
            }
            List(entries) { e in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Self.time.string(from: e.time)).monospacedDigit().foregroundStyle(.secondary)
                    Image(systemName: icon(e.kind)).foregroundStyle(color(e.kind)).frame(width: 16)
                    Text(e.message).textSelection(.enabled)
                }
                .font(.callout)
            }
            .listStyle(.bordered)
        }
    }

    private func icon(_ k: LogEntry.Kind) -> String {
        switch k {
        case .info: return "info.circle"
        case .seen: return "eye"
        case .away: return "eye.slash"
        case .warning: return "exclamationmark.triangle"
        case .lock: return "lock.fill"
        case .system: return "gearshape"
        case .error: return "xmark.octagon"
        }
    }

    private func color(_ k: LogEntry.Kind) -> Color {
        switch k {
        case .seen: return .green
        case .away: return .orange
        case .warning: return .orange
        case .lock: return .red
        case .error: return .red
        default: return .secondary
        }
    }
}

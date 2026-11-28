import SwiftUI
import WheelCore

/// The guided capture: one instruction at a time, saving good frames automatically.
struct EnrollmentView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var session: EnrollmentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Adding samples for \(session.personName)").font(.title2.weight(.semibold))
                Spacer()
                Text("Step \(min(session.index + 1, session.steps.count)) of \(session.steps.count) · \(session.savedTotal) saved")
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(session.index), total: Double(session.steps.count))

            HStack(alignment: .top, spacing: 16) {
                CameraFrameView(analysis: session.frame, mirror: true, showPoints: false)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(width: 560)

                VStack(alignment: .leading, spacing: 12) {
                    if let step = session.step {
                        Text(step.title).font(.title3.weight(.semibold))
                        Text(step.instruction).font(.body).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            ForEach(0..<step.samplesNeeded, id: \.self) { i in
                                Circle()
                                    .fill(i < session.capturedInStep ? Color.green : Color.secondary.opacity(0.25))
                                    .frame(width: 14, height: 14)
                            }
                        }
                    } else {
                        Label("All done", systemImage: "checkmark.seal.fill").font(.title3).foregroundStyle(.green)
                        Text("Saved \(session.savedTotal) samples. Try it in the Lab: the box around your face should turn green.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Label(session.feedback, systemImage: session.feedbackOK ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(session.feedbackOK ? .green : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                    if let t = session.lastThumb {
                        HStack {
                            Image(decorative: t, scale: 1).resizable().frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text("Last saved sample — what the model sees").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .frame(width: 300)
            }

            HStack {
                Button("Back") { session.back() }.disabled(session.index == 0)
                Button("Skip this step") { session.skip() }.disabled(session.step == nil)
                Spacer()
                Button(session.step == nil ? "Done" : "Finish now") { model.endEnrollment() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 920)
    }
}

import SwiftUI
import WheelCore

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: FaceStore
    @ViewState private var loginOn = LoginItem.isEnabled
    @ViewState private var loginError: String?
    @ViewState private var cameras = CameraService.availableCameras()

    var body: some View {
        Form {
            Section("Locking") {
                Picker("Lock after nobody is seen for", selection: $settings.absenceTimeout) {
                    ForEach([30.0, 60, 120, 180, 300, 600], id: \.self) { Text(label($0)).tag($0) }
                }
                Picker("Warn before locking", selection: $settings.warningDuration) {
                    ForEach([5.0, 10, 15, 30], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
                Toggle("Play a sound with the warning", isOn: $settings.playSound)
            }
            Section("Recognition") {
                HStack {
                    Text("Match threshold")
                    Slider(value: Binding(get: { settings.threshold }, set: { settings.threshold = ($0 * 100).rounded() / 100 }), in: 0.2...0.8)
                    Text(String(format: "%.2f", settings.threshold)).monospacedDigit().frame(width: 40)
                }
                if let s = SampleAnalysis.analyse(store.people).suggestedThreshold {
                    HStack {
                        Text("Suggested from your samples: \(String(format: "%.2f", s))").foregroundStyle(.secondary)
                        Button("Use") { settings.threshold = Double(s) }
                    }
                }
                Toggle("Any face keeps the Mac unlocked (no recognition)", isOn: $settings.anyFaceCounts)
                Picker("Check the camera every", selection: $settings.checkInterval) {
                    ForEach([0.5, 1, 2, 3], id: \.self) { Text($0 < 1 ? "½ second" : "\(Int($0)) second\($0 == 1 ? "" : "s")").tag($0) }
                }
            }
            Section("Camera") {
                Picker("Camera", selection: $settings.cameraID) {
                    Text("Built-in (automatic)").tag("")
                    ForEach(cameras) { Text($0.name).tag($0.id) }
                }
                Text("The camera light stays on while watching. Nothing is recorded or sent anywhere.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("App") {
                Toggle("Start at login", isOn: $loginOn)
                    .onChange(of: loginOn) { _, on in
                        do { try LoginItem.set(on); loginError = nil } catch {
                            loginError = error.localizedDescription
                            loginOn = LoginItem.isEnabled
                        }
                    }
                if LoginItem.needsApproval {
                    Text("Approve it in System Settings → General → Login Items.").font(.caption).foregroundStyle(.orange)
                }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
                HStack {
                    Button("Show log file") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.log]) }
                    Button("Show saved faces") { NSWorkspace.shared.activateFileViewerSelecting([AppPaths.faces]) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { cameras = CameraService.availableCameras(); loginOn = LoginItem.isEnabled }
    }

    private func label(_ s: Double) -> String {
        s < 60 ? "\(Int(s)) seconds" : (s == 60 ? "1 minute" : "\(Int(s / 60)) minutes")
    }
}

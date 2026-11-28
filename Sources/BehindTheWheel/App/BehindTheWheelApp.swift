import AppKit
import SwiftUI

@main
enum Entry {
    static func main() {
        // `BehindTheWheel --compare a.jpg b.jpg …` checks the face pipeline on photos, without the UI.
        if CommandLine.arguments.contains("--compare") {
            CompareTool.run(Array(CommandLine.arguments.drop { $0 != "--compare" }.dropFirst()))
            return
        }
        if CommandLine.arguments.contains("--add-photos") {
            PhotoImporter.runCLI(Array(CommandLine.arguments.drop { $0 != "--add-photos" }.dropFirst()))
            return
        }
        BehindTheWheelApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { AppModel.shared.start() }
    }
}

struct BehindTheWheelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environmentObject(model)
        } label: {
            MenuBarLabel().environmentObject(model)
        }

        Window("Behind the Wheel Lab", id: "lab") {
            LabView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.store)
                .environmentObject(model.log)
        }
        .defaultSize(width: 1240, height: 860)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Faces", id: "faces") {
            FacesView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.store)
        }
        .defaultSize(width: 980, height: 700)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(model.settings)
                .environmentObject(model.store)
        }
    }
}

/// The menu bar icon. It is created at launch, so it also opens windows the app asks for
/// (the Faces window on first launch), which SwiftUI only allows from inside a view.
struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.statusSymbol)
            .onAppear {
                if model.needsEnrollment { model.windowRequest = "faces" }
                handle(model.windowRequest)
            }
            .onChange(of: model.windowRequest) { _, id in handle(id) }
    }

    private func handle(_ id: String?) {
        guard let id else { return }
        model.windowRequest = nil
        openWindow(id: id)
        NSApp.activate()
    }
}

struct MenuContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.statusText)
        if let e = model.modelError { Text("⚠︎ \(e)") }
        Divider()
        Toggle("Watching", isOn: Binding(get: { model.isWatching }, set: { model.setWatching($0) }))
        Button("Open Lab…") { open("lab") }
        Button("Faces…") { open("faces") }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Lock Now") { model.lockNow() }
        Button("Quit Behind the Wheel") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func open(_ id: String) {
        openWindow(id: id)
        NSApp.activate()
    }
}

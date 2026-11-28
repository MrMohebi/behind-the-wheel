import SwiftUI
import UniformTypeIdentifiers
import WheelCore

/// Add your face and up to five other people, see their samples, and check how well they're told apart.
struct FacesView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: FaceStore
    @ViewState private var selection: UUID?
    @ViewState private var newName = ""
    @ViewState private var addingPerson = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("People (\(store.people.count) of \(Person.maxPeople))") {
                    ForEach(store.people) { p in
                        PersonRow(person: p).tag(p.id)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { addingPerson = true } label: { Label("Add person", systemImage: "plus") }
                    .disabled(!store.canAddPerson)
                    .help(store.canAddPerson ? "Add someone else" : "You can save up to \(Person.maxPeople) people")
                    .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240)
        } detail: {
            if let id = selection ?? store.people.first?.id, let p = store.person(id) {
                PersonDetail(person: p)
                    .id(p.id)
            } else {
                Text("Select a person")
            }
        }
        .sheet(isPresented: $addingPerson) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add a person").font(.headline)
                TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 280)
                HStack {
                    Spacer()
                    Button("Cancel") { addingPerson = false; newName = "" }
                    Button("Add") {
                        let name = newName.trimmingCharacters(in: .whitespaces)
                        if let p = store.addPerson(name: name.isEmpty ? "Person \(store.people.count + 1)" : name) { selection = p.id }
                        addingPerson = false
                        newName = ""
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
        .sheet(item: Binding(get: { model.enrollment }, set: { if $0 == nil { model.endEnrollment() } })) { session in
            EnrollmentView(session: session)
                .environmentObject(model)
        }
        .onAppear { NSApp.activate() }
    }
}

private struct PersonRow: View {
    let person: Person
    var body: some View {
        HStack(spacing: 10) {
            Thumb(data: person.samples.first?.thumbnail, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name + (person.isOwner ? " (you)" : "")).fontWeight(.medium)
                Text(person.samples.isEmpty ? "No samples yet" : "\(person.samples.count) samples")
                    .font(.caption).foregroundStyle(person.samples.isEmpty ? .orange : .secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct Thumb: View {
    let data: Data?
    var size: CGFloat = 64
    var body: some View {
        Group {
            if let data, let img = NSImage(data: data) {
                Image(nsImage: img).resizable().interpolation(.high)
            } else {
                Image(systemName: "person.crop.square").resizable().foregroundStyle(.tertiary).padding(size * 0.15)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.15))
    }
}

private struct PersonDetail: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: FaceStore
    @EnvironmentObject var settings: AppSettings
    let person: Person
    @ViewState private var name = ""
    @ViewState private var glasses = true
    @ViewState private var lighting = true
    @ViewState private var confirmDelete = false
    @ViewState private var photoReport: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .font(.title2)
                        .frame(maxWidth: 300)
                        .onSubmit { rename() }
                    if person.isOwner { Text("This is you").foregroundStyle(.secondary) }
                    Spacer()
                    if !person.isOwner {
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Remove person", systemImage: "trash") }
                    }
                }
                Toggle("Keeps the Mac unlocked when seen", isOn: Binding(
                    get: { person.keepsUnlocked },
                    set: { v in store.update(person.id) { $0.keepsUnlocked = v } }))
                    .disabled(person.isOwner)
                    .help(person.isOwner ? "You always keep the Mac unlocked" : "If off, this person is recognised but doesn't stop the Mac from locking")

                GroupBox("Add samples") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("The guided capture takes samples looking straight, left, right, up and down — without and with glasses, and in a second light. More variety means better recognition.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 16) {
                            Toggle("Include glasses steps", isOn: $glasses)
                            Toggle("Include a different-light step", isOn: $lighting)
                        }
                        HStack {
                            Button { model.startEnrollment(for: person.id, glasses: glasses, lighting: lighting) } label: {
                                Label("Start guided capture", systemImage: "camera.viewfinder")
                            }
                            .buttonStyle(.borderedProminent)
                            Button { model.startEnrollment(for: person.id, glasses: false, lighting: false, quick: true) } label: {
                                Label("Add one sample now", systemImage: "plus.viewfinder")
                            }
                        }
                        .disabled(model.permission != .authorized || person.samples.count >= Person.maxSamples)
                        HStack {
                            Button { pickPhotos() } label: { Label("Add from photo…", systemImage: "photo.badge.plus") }
                                .disabled(person.samples.count >= Person.maxSamples)
                            Text("Clear photos of just this person's face.").font(.caption).foregroundStyle(.secondary)
                        }
                        if let r = photoReport {
                            Text(r).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if model.permission != .authorized {
                            Text("Camera access is needed: System Settings → Privacy & Security → Camera.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .padding(4)
                }

                if person.isOwner { SampleCheck() }

                HStack {
                    Text("Samples (\(person.samples.count) of \(Person.maxSamples))").font(.headline)
                    Spacer()
                    if !person.samples.isEmpty {
                        Button("Delete all", role: .destructive) { store.update(person.id) { $0.samples.removeAll() } }
                            .buttonStyle(.link)
                    }
                }
                if person.samples.isEmpty {
                    Text("No samples yet.").foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], alignment: .leading, spacing: 10) {
                    ForEach(person.samples) { s in
                        SampleTile(sample: s) { store.removeSample(s.id, from: person.id) }
                    }
                }
            }
            .padding(20)
        }
        .onAppear { name = person.name }
        .onDisappear { rename() }
        .confirmationDialog("Remove \(person.name) and all their samples?", isPresented: $confirmDelete) {
            Button("Remove", role: .destructive) { store.remove(person.id) }
        }
    }

    private func pickPhotos() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose photos of \(person.name)"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        photoReport = "Reading \(panel.urls.count) photo(s)…"
        model.addPhotos(panel.urls, to: person.id) { photoReport = $0 }
    }

    private func rename() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty, n != person.name { store.update(person.id) { $0.name = n } }
    }
}

private struct SampleTile: View {
    let sample: FaceSample
    let onDelete: () -> Void
    @ViewState private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            Thumb(data: sample.thumbnail, size: 96)
                .overlay(alignment: .topTrailing) {
                    if hover {
                        Button(action: onDelete) { Image(systemName: "xmark.circle.fill").font(.title3) }
                            .buttonStyle(.plain)
                            .foregroundStyle(.white, .red)
                            .padding(3)
                    }
                }
            Text(sample.condition).font(.caption2).lineLimit(1).foregroundStyle(.secondary)
        }
        .frame(width: 104)
        .onHover { hover = $0 }
        .help("\(sample.condition) — \(sample.created.formatted(date: .abbreviated, time: .shortened))")
    }
}

/// How well your samples separate you from the other people saved here.
private struct SampleCheck: View {
    @EnvironmentObject var store: FaceStore
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let a = SampleAnalysis.analyse(store.people)
        GroupBox("Sample check") {
            VStack(alignment: .leading, spacing: 6) {
                if let typical = a.ownerTypical, let weak = a.ownerWeakest {
                    row("Your samples match each other", String(format: "typically %.2f", typical))
                    row("Least like the others", String(format: "%@ (%.2f)", weak.condition, weak.score))
                    if let other = a.closestOther {
                        row("Closest other person", String(format: "%@ (%.2f)", other.name, other.score))
                    } else {
                        row("Closest other person", "nobody else saved")
                    }
                    if let s = a.suggestedThreshold {
                        HStack {
                            row("Suggested threshold", String(format: "%.2f (now %.2f)", s, settings.threshold))
                            Button("Use") { settings.threshold = Double(s) }
                        }
                    }
                    if weak.score < Float(settings.threshold) {
                        Text("“\(weak.condition)” is below the threshold compared with your other samples. Adding a few more samples in that condition helps.")
                            .font(.caption).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let other = a.closestOther, other.score >= Float(settings.threshold) {
                        Text("\(other.name) scores above the threshold against your samples, so they could be taken for you. Raise the threshold or retake samples.")
                            .font(.caption).foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Save at least two of your samples to see this.").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .padding(4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ l: String, _ v: String) -> some View {
        HStack { Text(l).foregroundStyle(.secondary); Spacer(); Text(v).monospacedDigit() }
    }
}

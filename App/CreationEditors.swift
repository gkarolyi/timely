import SwiftUI
import TimelyCore

struct NewProjectEditor: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = "007AFF"
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("New Project").font(TimelyStyle.font(23, .semibold))
            TextField("Project name", text: $name).textFieldStyle(.roundedBorder).focused($focused)
            HStack(spacing: 14) {
                Text("Color").foregroundStyle(TimelyStyle.secondary)
                Spacer()
                ForEach(TimelyStyle.palette, id: \.self) { hex in
                    Button { color = hex } label: {
                        Circle().fill(TimelyStyle.color(hex)).frame(width: 25, height: 25)
                            .overlay {
                                if color == hex { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) }
                            }
                    }.buttonStyle(.plain).accessibilityLabel("\(TimelyStyle.colorName(hex)) project color")
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create Project") {
                    do {
                        try app.commit { try $0.createProject(name, colorHex: color) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(Ledger.trimmed(name).isEmpty)
            }
        }.padding(28).frame(width: 380).onAppear { focused = true }
    }
}

struct NewSessionEditor: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var projectID: UUID?
    @State private var note = ""
    @State private var start = Date().addingTimeInterval(-3600)
    @State private var stop = Date()
    @State private var error: String?
    @State private var showingNewProject = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("New Session").font(TimelyStyle.font(23, .semibold))
            if app.ledger.projects.isEmpty {
                Text("Create a project before adding a session.").foregroundStyle(TimelyStyle.secondary)
                Button("New Project…") { showingNewProject = true }
            } else {
                Picker("Project", selection: $projectID) {
                    ForEach(app.ledger.projects) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField("Session description", text: $note).textFieldStyle(.roundedBorder)
                DatePicker("Start", selection: $start)
                DatePicker("End", selection: $stop)
                Text(timeTotal(stop.timeIntervalSince(start), seconds: true)).foregroundStyle(TimelyStyle.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Session") {
                    guard let projectID else { return }
                    do {
                        try app.commit { try $0.addSession(projectID: projectID, start: start, stop: stop, note: note) }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(projectID == nil || stop < start)
            }
        }.padding(28).frame(width: 420)
        .onAppear { projectID = app.ledger.mostRecentProjectID ?? app.ledger.projects.first?.id }
        .onChange(of: app.ledger.projects) { _, projects in if projectID == nil { projectID = projects.first?.id } }
        .sheet(isPresented: $showingNewProject) { NewProjectEditor(app: app) }
    }
}

import AppKit
import SwiftUI
import TimelyCore

@MainActor
final class JournalModel: ObservableObject {
    enum Mode: String, CaseIterable { case byDay = "By Day", allTime = "All Time" }
    enum Sheet: Identifiable {
        case edit(Session), rename(Project)

        var id: UUID {
            switch self {
            case let .edit(session): return session.id
            case let .rename(project): return project.id
            }
        }
    }

    @Published private(set) var mode = Mode(rawValue: UserDefaults.standard.string(forKey: "journalView") ?? "") ?? .byDay
    @Published var summarySelection: Summary.ID?
    @Published var sessionSelection: UUID?
    @Published private(set) var detail: Summary.ID?
    @Published var sheet: Sheet?
    @Published private(set) var calendar = Calendar.current
    let app: AppModel

    init(app: AppModel) { self.app = app }

    var sessions: [Session] {
        detail.map { app.ledger.completedSessions(for: $0, calendar: calendar) } ?? []
    }
    var selectedSession: Session? { sessions.first { $0.id == sessionSelection } }
    var project: Project? { (detail ?? summarySelection).flatMap { app.ledger.project($0.projectID) } }

    func refreshCalendar() {
        let current = Calendar.current
        guard current != calendar else { return }
        if let detail, detail.day != nil { back() }
        if mode == .byDay { summarySelection = nil }
        calendar = current
    }

    func setMode(_ newMode: Mode) {
        guard mode != newMode, sheet == nil else { return }
        back()
        summarySelection = nil
        mode = newMode
        UserDefaults.standard.set(newMode.rawValue, forKey: "journalView")
    }

    func open(_ id: Summary.ID) {
        summarySelection = id
        detail = id
        sessionSelection = sessions.first?.id
    }

    func back() {
        if let detail { summarySelection = detail }
        detail = nil
        sessionSelection = nil
    }

    func openSelection() {
        if detail == nil {
            if let summarySelection,
               app.ledger.summaries(byDay: mode == .byDay, calendar: calendar).contains(where: { $0.id == summarySelection }) {
                open(summarySelection)
            }
        } else if let selectedSession { sheet = .edit(selectedSession) }
    }

    func copy(_ id: UUID) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Quicklink.startURL(id), forType: .string)
    }
}

private struct TimerHeader: View {
    @ObservedObject var app: AppModel
    @State private var showingPicker = false
    @State private var errorMessage: String?
    @State private var selectedProjectID: UUID?

    private var selectedProject: Project? {
        let id = app.ledger.active?.projectID ?? selectedProjectID
            ?? app.ledger.sessions.max(by: { $0.start < $1.start })?.projectID
        return id.flatMap { app.ledger.project($0) }
    }

    var body: some View {
        HStack(spacing: 12) {
                    Menu {
                        ForEach(app.ledger.projects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { project in
                            Button {
                                select(project)
                            } label: {
                                if project.id == selectedProject?.id {
                                    Label(project.name, systemImage: "checkmark")
                                } else if app.ledger.active != nil {
                                    Text("Switch to \(project.name)")
                                } else {
                                    Text(project.name)
                                }
                            }
                        }
                        if !app.ledger.projects.isEmpty { Divider() }
                        Button("Find or Create Project…") { showingPicker = true }
                    } label: {
                        Text(selectedProject?.name ?? "Choose Project")
                            .lineLimit(1)
                    }
                    .help(app.ledger.active == nil ? "Choose a project" : "Choose a project to switch timers")
                    .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
                        WindowProjectPicker(app: app, isPresented: $showingPicker)
                    }

                Spacer(minLength: 8)
                if let active = app.ledger.active {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(elapsedLabel(context.date.timeIntervalSince(active.start)))
                            .font(.title3.monospacedDigit())
                    }
                } else {
                    Text("00:00:00")
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Button {
                    toggleTimer()
                } label: {
                    Image(systemName: app.ledger.active == nil ? "play.fill" : "stop.fill")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(app.ledger.active == nil ? "Start Timer" : "Stop Timer")
                .help(app.ledger.active == nil ? "Start Timer" : "Stop Timer")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onReceive(NotificationCenter.default.publisher(for: .toggleTimelyTimer)) { _ in
            toggleTimer()
        }
        .onChange(of: app.ledger.active?.projectID) { _, id in
            if let id { selectedProjectID = id }
        }
        .alert("Timer Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func select(_ project: Project) {
        if app.ledger.active != nil {
            do {
                try app.commit { try $0.start(project.id, at: Date()) }
                selectedProjectID = project.id
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            selectedProjectID = project.id
        }
    }

    private func toggleTimer() {
        do {
            if app.ledger.active != nil {
                try app.commit { try $0.stop(at: Date()) }
            } else if let project = selectedProject {
                try app.commit { try $0.start(project.id, at: Date()) }
            } else {
                showingPicker = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct WindowProjectPicker: View {
    @StateObject private var model: PickerModel
    @ObservedObject var app: AppModel
    @Binding var isPresented: Bool

    init(app: AppModel, isPresented: Binding<Bool>) {
        self.app = app
        self._isPresented = isPresented
        self._model = StateObject(wrappedValue: PickerModel(app: app, message: nil))
    }

    var body: some View {
        ProjectPicker(model: model, app: app)
            .onAppear { model.dismiss = { isPresented = false } }
    }
}

private struct SummaryRow: View {
    let row: Summary
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(row.name)
                .lineLimit(1)
            Spacer(minLength: 12)
            Text(elapsedLabel(row.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button(action: open) {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("View and edit sessions")
            .accessibilityLabel("View and edit sessions for \(row.name)")
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}

struct JournalView: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    @FocusState private var tableFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error = app.loadError {
                ContentUnavailableView("Data Unavailable", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
            } else {
                TimerHeader(app: app)
                Divider()
                if let detail = model.detail {
                    detailView(detail)
                } else {
                    summaryView
                }
            }
        }
        .frame(minWidth: 480, minHeight: 295)
        .sheet(item: $model.sheet, onDismiss: { tableFocused = true }) { sheet in
            switch sheet {
            case let .edit(session): SessionEditor(app: app, session: session)
            case let .rename(project): RenameEditor(app: app, project: project)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in model.refreshCalendar() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshCalendar() }
    }

    private var summaryView: some View {
        let byDay = model.mode == .byDay
        let rows = app.ledger.summaries(byDay: byDay, calendar: model.calendar)
        let groups = Dictionary(grouping: rows) { $0.id.day }
        let days = groups.keys.compactMap { $0 }.sorted(by: >)
        return List(selection: $model.summarySelection) {
            if byDay {
                ForEach(days, id: \.self) { day in
                    Section {
                        ForEach(groups[day] ?? []) { row in
                            SummaryRow(row: row, open: { model.open(row.id) })
                                .tag(row.id)
                        }
                    } header: {
                        Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.headline)
                            .textCase(nil)
                            .padding(.top, 12)
                    }
                }
            } else {
                Section {
                    ForEach(rows) { row in
                        SummaryRow(row: row, open: { model.open(row.id) })
                            .tag(row.id)
                    }
                } header: {
                    Text("Projects")
                        .font(.headline)
                        .textCase(nil)
                        .padding(.top, 12)
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: false))
        .padding(.horizontal, 12)
        .contextMenu(forSelectionType: Summary.ID.self) { ids in
            if let id = ids.first, let project = app.ledger.project(id.projectID) {
                Button("Open Sessions") { model.open(id) }
                Button("Copy Raycast Quicklink") { model.copy(project.id) }
                Button("Rename Project…") { model.sheet = .rename(project) }
            }
        } primaryAction: { ids in
            if let id = ids.first { model.open(id) }
        }
        .overlay {
            if rows.isEmpty {
                Text(byDay ? "No completed sessions" : "No projects")
                    .foregroundStyle(.secondary).allowsHitTesting(false)
            }
        }
        .focused($tableFocused)
        .onKeyPress(.return) { model.openSelection(); return .handled }
        .onAppear { tableFocused = true }
        .onChange(of: model.mode) { _, _ in tableFocused = true }
    }

    private func detailView(_ detail: Summary.ID) -> some View {
        let sessions = model.sessions
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { model.back() } label: { Label("Back", systemImage: "chevron.left") }
                Text(app.ledger.project(detail.projectID)?.name ?? "Sessions").font(.headline)
                if let day = detail.day {
                    Text(day.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            Divider()
            Table(sessions, selection: $model.sessionSelection) {
                TableColumn("Start") { session in Text(session.start.formatted(date: .abbreviated, time: .standard)) }
                TableColumn("Stop") { session in
                    if let stop = session.stop { Text(stop.formatted(date: .abbreviated, time: .standard)) }
                }
                TableColumn("Duration") { session in
                    Text(elapsedLabel((session.stop ?? session.start).timeIntervalSince(session.start))).monospacedDigit()
                }
                .width(90)
                TableColumn("") { session in
                    Button { model.sheet = .edit(session) } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.borderless)
                    .help("Edit session")
                    .accessibilityLabel("Edit session")
                }
                .width(36)
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let session = sessions.first(where: { ids.contains($0.id) }) {
                    Button("Edit Session…") { model.sheet = .edit(session) }
                }
            } primaryAction: { ids in
                if let session = sessions.first(where: { ids.contains($0.id) }) { model.sheet = .edit(session) }
            }
            .overlay {
                if sessions.isEmpty { Text("No sessions for this selection").foregroundStyle(.secondary).allowsHitTesting(false) }
            }
            .focused($tableFocused)
            .onKeyPress(.return) { model.openSelection(); return .handled }
            .onAppear { tableFocused = true }
        }
    }
}

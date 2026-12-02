import AppKit
import SwiftUI
import TimelyCore

// Shared design tokens keep all three timer surfaces consistent.
enum TimelyStyle {
    static let palette = ["007AFF", "AF52DE", "FF9500", "34C759", "FF2D55", "5AC8FA"]
    static func colorName(_ hex: String) -> String {
        switch hex {
        case "AF52DE": return "Purple"
        case "FF9500": return "Orange"
        case "34C759": return "Green"
        case "FF2D55": return "Pink"
        case "5AC8FA": return "Cyan"
        default: return "Blue"
        }
    }
    static func color(_ hex: String) -> Color {
        let value = UInt32(hex, radix: 16) ?? 0x007AFF
        return Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
    static func adaptive(_ light: String, _ dark: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            let value = UInt32(hex, radix: 16) ?? 0
            return NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
    static let background = adaptive("FFFFFF", "242426")
    static let sidebar = adaptive("F5F5F7", "29292D")
    static let toolbar = adaptive("FAFAFC", "29292D")
    static let primary = adaptive("1D1D1F", "F5F5F7")
    static let secondary = adaptive("6E6E73", "98989D")
    static let separator = adaptive("F0F0F2", "343437")
    static let selection = adaptive("FFFFFF", "48484C")
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

func timeTotal(_ duration: TimeInterval, seconds: Bool = false) -> String {
    let value = Int(max(0, duration))
    let hours = value / 3600, minutes = value / 60 % 60
    if seconds {
        if hours > 0 { return "\(hours)h \(minutes)m \(value % 60)s" }
        return minutes > 0 ? "\(minutes)m \(value % 60)s" : "\(value % 60)s"
    }
    return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
}

extension AppModel {
    func projectColor(_ id: UUID) -> Color {
        let index = ledger.projects.firstIndex { $0.id == id } ?? 0
        return TimelyStyle.color(ledger.project(id)?.colorHex ?? TimelyStyle.palette[index % TimelyStyle.palette.count])
    }

    func duration(in interval: DateInterval? = nil, projectID: UUID? = nil, now: Date = .now) -> TimeInterval {
        ledger.sessions.reduce(0) { total, session in
            guard projectID == nil || session.projectID == projectID else { return total }
            let start = max(session.start, interval?.start ?? session.start)
            let end = min(session.stop ?? now, interval?.end ?? now)
            return total + max(0, end.timeIntervalSince(start))
        }
    }

    func sessions(in interval: DateInterval, projectID: UUID? = nil, now: Date = .now) -> [Session] {
        ledger.sessions.filter {
            (projectID == nil || $0.projectID == projectID) &&
            $0.start < interval.end && ($0.stop ?? now) >= interval.start
        }.sorted { $0.start > $1.start }
    }
}

struct ProjectDot: View {
    let color: Color
    var size: CGFloat = 6
    var body: some View { Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true) }
}

struct QuietIcon: View {
    let symbol: String
    let label: String
    var size: CGFloat = 17
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .regular))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(TimelyStyle.secondary)
        .accessibilityLabel(label).help(label)
    }
}

struct TimerControl: View {
    let running: Bool
    var size: CGFloat = 48
    var muted = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: running ? "stop.fill" : "play.fill")
                .font(.system(size: size == 48 ? 15 : 18, weight: .medium))
                .foregroundStyle(muted ? TimelyStyle.secondary : Color.accentColor)
                .frame(width: size, height: size)
                .background(TimelyStyle.adaptive("FFFFFF", "D9D9DD"), in: Circle())
                .overlay(Circle().strokeBorder(TimelyStyle.adaptive("ECECF0", "AAAAAF"), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.06), radius: 7, y: 2)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(running ? "Stop Timer" : "Start Timer")
        .help(running ? "Stop timer" : "Start timer")
    }
}

@MainActor
final class JournalModel: ObservableObject {
    enum Mode: String, CaseIterable {
        case overview = "Overview", byDay = "By day", allTime = "By project"
        var symbol: String {
            switch self {
            case .overview: return "square.grid.2x2"
            case .byDay: return "calendar"
            case .allTime: return "folder"
            }
        }
    }
    enum Sheet: Identifiable {
        case edit(Session), rename(Project), project, session
        var id: String {
            switch self {
            case .edit(let session): return session.id.uuidString
            case .rename(let project): return project.id.uuidString
            case .project: return "new-project"
            case .session: return "new-session"
            }
        }
    }
    @Published private(set) var mode = Mode.overview
    @Published var selectedProjectID: UUID?
    @Published var selectedDay = Calendar.current.startOfDay(for: Date())
    @Published var weekOffset = 0
    @Published var expandedDays: Set<Date> = [Calendar.current.startOfDay(for: Date())]
    @Published var query = ""
    @Published var showingSearch = false
    @Published var showingPicker = false
    @Published var showingSettings = false
    @Published var sheet: Sheet?
    @Published var errorMessage: String?
    @Published var summarySelection: Summary.ID?
    @Published var sessionSelection: UUID?
    @Published private(set) var detail: Summary.ID?
    @Published private(set) var calendar = Calendar.current
    let app: AppModel
    init(app: AppModel) { self.app = app }

    var project: Project? {
        (selectedProjectID ?? app.ledger.mostRecentProjectID ?? app.ledger.projects.first?.id).flatMap { app.ledger.project($0) }
    }
    var selectedSession: Session? { app.ledger.sessions.first { $0.id == sessionSelection } }
    var sessions: [Session] { app.ledger.sessions }
    var week: DateInterval {
        var mondayCalendar = calendar
        mondayCalendar.firstWeekday = 2
        let date = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: Date()) ?? Date()
        return mondayCalendar.dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: date, duration: 604800)
    }
    var weekDays: [Date] { (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) } }
    var weekLabel: String {
        let end = calendar.date(byAdding: .day, value: -1, to: week.end) ?? week.end
        if calendar.component(.month, from: week.start) == calendar.component(.month, from: end) {
            return "\(week.start.formatted(.dateTime.month(.abbreviated).day()))–\(calendar.component(.day, from: end))"
        }
        return "\(week.start.formatted(.dateTime.month(.abbreviated).day()))–\(end.formatted(.dateTime.month(.abbreviated).day()))"
    }
    func dayInterval(_ day: Date) -> DateInterval {
        calendar.dateInterval(of: .day, for: day) ?? DateInterval(start: day, duration: 86400)
    }
    func setMode(_ newMode: Mode) { mode = newMode; detail = nil }
    func selectProject(_ id: UUID) { selectedProjectID = id; setMode(.allTime) }
    func refreshCalendar() { calendar = .current }
    func open(_ id: Summary.ID) { selectProject(id.projectID) }
    func back() { setMode(.overview) }
    func openSelection() { if let selectedSession, selectedSession.stop != nil { sheet = .edit(selectedSession) } }
    func copy(_ id: UUID) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Quicklink.startURL(id), forType: .string)
    }
    func toggle(_ id: UUID? = nil) {
        do {
            if let id {
                if app.ledger.active?.projectID == id { try app.commit { try $0.stop(at: .now) } }
                else { try app.commit { try $0.start(id, at: .now) } }
            } else if app.ledger.active != nil { try app.commit { try $0.stop(at: .now) } }
            else if let id = app.ledger.mostRecentProjectID { try app.commit { try $0.start(id, at: .now) } }
            else { showingPicker = true }
        } catch { errorMessage = error.localizedDescription }
    }
    func shiftWeek(_ offset: Int) {
        weekOffset += offset
        selectedDay = week.start
        expandedDays = [selectedDay]
    }
}

struct JournalView: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    @State private var sidebarHidden = false
    @State private var compactNavigation = false
    @AppStorage("timelyAccent") private var accent = "007AFF"
    @AppStorage("timelyAppearance") private var appearance = "System"

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 900
            HStack(spacing: 0) {
                if !compact && !sidebarHidden {
                    JournalSidebar(model: model, app: app, hide: { sidebarHidden = true })
                        .frame(width: 208)
                }
                VStack(spacing: 0) {
                    toolbar(compact: compact, showsSidebar: !compact && !sidebarHidden)
                    if let error = app.loadError {
                        ContentUnavailableView("Data Unavailable", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
                    } else {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            ScrollView {
                                VStack(spacing: 0) {
                                    if model.showingSearch {
                                        HStack {
                                            Image(systemName: "magnifyingglass").foregroundStyle(TimelyStyle.secondary)
                                            TextField("Search sessions and projects", text: $model.query)
                                                .textFieldStyle(.plain).accessibilityLabel("Search sessions and projects")
                                            QuietIcon(symbol: "xmark", label: "Close search", size: 12) {
                                                model.query = ""; model.showingSearch = false
                                            }
                                        }
                                        .padding(10).background(TimelyStyle.sidebar, in: RoundedRectangle(cornerRadius: 8))
                                        .padding(.bottom, 20)
                                    }
                                    switch model.mode {
                                    case .overview: OverviewContent(model: model, app: app, now: context.date)
                                    case .byDay: DayContent(model: model, app: app, compact: compact, now: context.date)
                                    case .allTime: ProjectContent(model: model, app: app, compact: compact, now: context.date)
                                    }
                                }
                                .padding(.horizontal, compact ? 24 : 40)
                                .padding(.top, 29)
                                .padding(.bottom, 30)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(TimelyStyle.background)
            .background(WindowChrome(compact: compact))
        }
        .ignoresSafeArea()
        .frame(minWidth: 480, minHeight: 520)
        .font(TimelyStyle.font(13))
        .foregroundStyle(TimelyStyle.primary)
        .tint(TimelyStyle.color(accent))
        .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
        .onChange(of: model.mode) { _, _ in compactNavigation = false }
        .onChange(of: model.selectedProjectID) { _, _ in compactNavigation = false }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .edit(let session): SessionEditor(app: app, session: session)
            case .rename(let project): RenameEditor(app: app, project: project)
            case .project: NewProjectEditor(app: app)
            case .session: NewSessionEditor(app: app)
            }
        }
        .sheet(isPresented: $model.showingSettings) { TimelySettings() }
        .popover(isPresented: $model.showingPicker) { WindowProjectPicker(app: app) }
        .alert("Timer Error", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: .toggleTimelyTimer)) { _ in model.toggle() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in model.refreshCalendar() }
    }

    private func toolbar(compact: Bool, showsSidebar: Bool) -> some View {
        HStack(spacing: 12) {
            if !showsSidebar {
                QuietIcon(symbol: "sidebar.left", label: "Show sidebar") {
                    if compact { compactNavigation.toggle() } else { sidebarHidden = false }
                }
                .popover(isPresented: $compactNavigation, arrowEdge: .bottom) {
                    JournalSidebar(model: model, app: app, hide: { compactNavigation = false }).frame(width: 208, height: 500)
                }
                .padding(.leading, compact ? 12 : 80)
            }
            Text(model.mode.rawValue).font(TimelyStyle.font(16, .semibold))
                .padding(.leading, showsSidebar ? 24 : 0)
            Spacer()
            HStack(spacing: 5) {
                QuietIcon(symbol: "magnifyingglass", label: "Search", size: 15) { model.showingSearch.toggle() }
                Rectangle().fill(TimelyStyle.separator).frame(width: 1, height: 16)
                Menu {
                    Button("New Session…") { model.sheet = .session }
                    Button("New Project…") { model.sheet = .project }
                } label: { Image(systemName: "plus").font(.system(size: 16)).frame(width: 30, height: 30) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().tint(TimelyStyle.secondary)
                .accessibilityLabel("Add").help("Add session or project")
            }
            .padding(.horizontal, 7).frame(height: 36)
            .background(TimelyStyle.selection.opacity(0.7), in: Capsule())
            .padding(.trailing, 20)
        }
        .frame(height: 64).background(TimelyStyle.toolbar)
    }
}

private struct JournalSidebar: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    let hide: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Spacer(); QuietIcon(symbol: "sidebar.left", label: "Hide sidebar", size: 15, action: hide) }
                .padding(.trailing, 24).frame(height: 64)
            VStack(spacing: 4) {
                ForEach(JournalModel.Mode.allCases, id: \.self) { mode in
                    Button { model.setMode(mode) } label: {
                        HStack(spacing: 11) {
                            Image(systemName: mode.symbol).foregroundStyle(Color.accentColor).frame(width: 18)
                            Text(mode.rawValue).font(TimelyStyle.font(13, model.mode == mode ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(model.mode == mode ? TimelyStyle.selection : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(model.mode == mode ? .isSelected : [])
                }
            }.padding(.horizontal, 16).padding(.top, 16)
            HStack {
                Text("Projects").font(TimelyStyle.font(11, .medium))
                Spacer()
                QuietIcon(symbol: "plus", label: "New project", size: 13) { model.sheet = .project }
            }.foregroundStyle(TimelyStyle.secondary).padding(.leading, 28).padding(.trailing, 23).padding(.top, 28)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(app.ledger.projects) { project in
                        Button { model.selectProject(project.id) } label: {
                            HStack(spacing: 11) {
                                ProjectDot(color: app.projectColor(project.id))
                                Text(project.name).font(TimelyStyle.font(12)).lineLimit(1)
                                Spacer(minLength: 0)
                            }.padding(.horizontal, 15).frame(height: 34).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Rename Project…") { model.sheet = .rename(project) }
                            Button("Copy Raycast Quicklink") { model.copy(project.id) }
                            Menu("Project Color") {
                                ForEach(TimelyStyle.palette, id: \.self) { hex in
                                    Button(TimelyStyle.colorName(hex)) {
                                        do { try app.commit { try $0.setColor(project.id, hex: hex) } }
                                        catch { model.errorMessage = error.localizedDescription }
                                    }
                                }
                            }
                        }
                    }
                }.padding(.horizontal, 16)
            }.padding(.top, 4)
            Spacer(minLength: 0)
            QuietIcon(symbol: "gearshape", label: "Settings") { model.showingSettings = true }
                .padding(.leading, 14).padding(.bottom, 14)
        }
        .background(TimelyStyle.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(TimelyStyle.adaptive("E5E5E8", "3B3B40")).frame(width: 1) }
    }
}

private struct OverviewContent: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    let now: Date
    @State private var period = "Today"
    private var today: DateInterval { model.dayInterval(now) }
    private var selectedInterval: DateInterval? { period == "Today" ? today : period == "This week" ? model.week : nil }
    private var projects: [Project] {
        app.ledger.projects.filter {
            (period != "Today" || app.duration(in: today, projectID: $0.id, now: now) > 0) &&
            (model.query.isEmpty || $0.name.localizedCaseInsensitiveContains(model.query))
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Today").font(TimelyStyle.font(23, .semibold))
                    Text(now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(TimelyStyle.font(13)).foregroundStyle(TimelyStyle.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text(timeTotal(app.duration(in: today, now: now))).font(TimelyStyle.font(23, .medium))
                }
            }.frame(height: 52, alignment: .top)
            OverviewTimer(model: model, app: app, now: now).frame(height: 196, alignment: .top).padding(.top, 28)
            HStack {
                Text("Projects").font(TimelyStyle.font(17, .semibold))
                Spacer()
                Menu {
                    ForEach(["Today", "This week", "All time"], id: \.self) { option in Button(option) { period = option } }
                } label: {
                    HStack(spacing: 7) { Text(period); Image(systemName: "chevron.down").font(.system(size: 9)) }
                        .font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary)
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                QuietIcon(symbol: "plus", label: "New project") { model.sheet = .project }.padding(.leading, 24)
            }.frame(height: 28).padding(.bottom, 17)
            if projects.isEmpty {
                ContentUnavailableView("No Projects", systemImage: "folder", description: Text("Create a project to start tracking your time."))
                    .frame(minHeight: 180)
            } else {
                VStack(spacing: 0) {
                    ForEach(projects) { project in
                        OverviewProjectRow(project: project, app: app, now: now, interval: selectedInterval,
                                           open: { model.selectProject(project.id) }, toggle: { model.toggle(project.id) })
                        if project.id != projects.last?.id { TimelyDivider().padding(.leading, 24) }
                    }
                }
            }
            HStack {
                Text("This week").font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary)
                Spacer()
                Text(timeTotal(app.duration(in: model.week, now: now))).font(TimelyStyle.font(16, .medium))
                    .padding(.trailing, 60)
            }
            .padding(.top, 20).overlay(alignment: .top) { TimelyDivider() }.padding(.top, 28)
        }
    }
}

private struct OverviewTimer: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    let now: Date
    @State private var note = ""
    @State private var editingDescription = false
    @FocusState private var editingNote: Bool
    var body: some View {
        HStack(spacing: 24) {
            VStack(spacing: 0) {
            Text(elapsedLabel(app.ledger.active.map { now.timeIntervalSince($0.start) } ?? 0))
                .font(TimelyStyle.font(60, .light)).monospacedDigit().frame(height: 73)
            Button { model.showingPicker = true } label: {
                Text(app.ledger.active.flatMap { app.ledger.project($0.projectID)?.name } ?? "Choose a project")
                    .font(TimelyStyle.font(17, .medium)).lineLimit(1)
            }.buttonStyle(.plain).padding(.top, 4).accessibilityLabel("Choose project")
            if let active = app.ledger.active {
                Group {
                    if editingDescription {
                        TextField("Add a description", text: $note)
                            .textFieldStyle(.plain).multilineTextAlignment(.center)
                            .focused($editingNote)
                            .accessibilityLabel("Session description")
                            .onAppear { editingNote = true }
                            .onSubmit { saveNote(active.id); editingDescription = false }
                            .onChange(of: editingNote) { _, editing in
                                if !editing { saveNote(active.id); editingDescription = false }
                            }
                    } else {
                        Button {
                            note = active.note ?? ""
                            editingDescription = true
                        } label: { Text(active.note?.isEmpty == false ? active.note ?? "" : "Add a description") }
                            .buttonStyle(.plain).accessibilityLabel("Edit description")
                    }
                }
                .font(TimelyStyle.font(13)).foregroundStyle(TimelyStyle.secondary)
                .frame(maxWidth: 360).padding(.top, 7)
                .onChange(of: active.id, initial: true) { _, _ in note = active.note ?? "" }
            } else {
                Text("Pick up where you left off.").font(TimelyStyle.font(13)).foregroundStyle(TimelyStyle.secondary).padding(.top, 7)
            }
            }
            .frame(maxWidth: 300)
            TimerControl(running: app.ledger.active != nil) { model.toggle() }
        }.frame(maxWidth: .infinity)
    }
    private func saveNote(_ id: UUID) {
        do { try app.commit { try $0.setNote(id, note: note) } }
        catch { model.errorMessage = error.localizedDescription }
    }
}

private struct OverviewProjectRow: View {
    let project: Project
    @ObservedObject var app: AppModel
    let now: Date
    let interval: DateInterval?
    let open: () -> Void
    let toggle: () -> Void
    private var running: Bool { app.ledger.active?.projectID == project.id }
    var body: some View {
        HStack(spacing: 15) {
            ProjectDot(color: app.projectColor(project.id), size: 7)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(project.name).font(TimelyStyle.font(14, .medium)).foregroundStyle(TimelyStyle.primary).lineLimit(1)
                    Text(subtitle).font(TimelyStyle.font(12)).foregroundStyle(running ? Color.accentColor : TimelyStyle.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Text(timeTotal(app.duration(in: interval, projectID: project.id, now: now)))
                .font(TimelyStyle.font(14, .medium)).monospacedDigit().padding(.trailing, 30)
            Button(action: toggle) {
                Image(systemName: running ? "stop.fill" : "play.fill").font(.system(size: 12))
                    .foregroundStyle(running ? Color.accentColor : TimelyStyle.secondary).frame(width: 28, height: 32)
            }.buttonStyle(.plain).accessibilityLabel("\(running ? "Stop" : "Start") \(project.name)")
        }.frame(height: 69)
    }
    private var subtitle: String {
        if running { return "Tracking now" }
        if let last = app.ledger.sessions.filter({ $0.projectID == project.id }).max(by: { $0.start < $1.start }) {
            return "Last tracked at \((last.stop ?? last.start).formatted(.dateTime.hour().minute()))"
        }
        return "Not tracked yet"
    }
}

private struct DayContent: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    let compact: Bool
    let now: Date
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                HStack(spacing: compact ? 14 : 32) {
                    Text(model.weekLabel).font(TimelyStyle.font(23, .semibold))
                    HStack(spacing: 2) {
                        QuietIcon(symbol: "chevron.left", label: "Previous week", size: 12) { model.shiftWeek(-1) }
                        QuietIcon(symbol: "chevron.right", label: "Next week", size: 12) { model.shiftWeek(1) }
                    }
                }
                Spacer(minLength: 5)
                VStack(alignment: .trailing, spacing: 7) {
                    Text(timeTotal(app.duration(in: model.week, now: now))).font(TimelyStyle.font(23, .medium))
                    Button(model.weekOffset == 0 ? "This week" : "Back to this week") {
                        model.weekOffset = 0; model.selectedDay = model.calendar.startOfDay(for: now)
                        model.expandedDays = [model.selectedDay]
                    }.buttonStyle(.plain).font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary)
                }
            }.frame(height: 69, alignment: .top)
            HStack(spacing: compact ? 6 : 8) {
                ForEach(model.weekDays, id: \.self) { day in
                    WeekDayCell(day: day, total: app.duration(in: model.dayInterval(day), now: now),
                                selected: model.calendar.isDate(day, inSameDayAs: model.selectedDay)) {
                        model.selectedDay = day
                        model.expandedDays.insert(day)
                    }
                }
            }.frame(height: 94)
            VStack(spacing: 0) {
                ForEach(visibleDays, id: \.self) { day in
                    SessionDayGroup(model: model, app: app, day: day, projectID: nil, compact: compact,
                                    collapsible: true, now: now)
                }
            }.padding(.top, 32)
        }
    }
    private var visibleDays: [Date] {
        model.weekDays.reversed().filter {
            !app.sessions(in: model.dayInterval($0), now: now).isEmpty || model.calendar.isDate($0, inSameDayAs: model.selectedDay)
        }
    }
}

private struct WeekDayCell: View {
    let day: Date
    let total: TimeInterval
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(TimelyStyle.font(11)).padding(.top, 11)
                Text(day.formatted(.dateTime.day())).font(TimelyStyle.font(24, .medium)).padding(.top, 6)
                Text(total > 0 ? timeTotal(total) : "—").font(TimelyStyle.font(10)).padding(.top, 9)
            }
            .foregroundStyle(selected ? Color.white : TimelyStyle.primary)
            .frame(maxWidth: .infinity).frame(height: 94, alignment: .top)
            .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(timeTotal(total))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ProjectContent: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    let compact: Bool
    let now: Date
    @State private var period = "All time"
    var body: some View {
        if let project = model.project {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        Menu {
                            ForEach(app.ledger.projects) { project in Button(project.name) { model.selectedProjectID = project.id } }
                        } label: {
                            HStack(spacing: 12) {
                                ProjectDot(color: app.projectColor(project.id))
                                Text(project.name).font(TimelyStyle.font(23, .semibold)).lineLimit(1)
                                Image(systemName: "chevron.down").font(.system(size: 11)).padding(.leading, 8)
                            }
                        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true).tint(TimelyStyle.primary)
                        Menu {
                            Button("This week") { period = "This week" }
                            Button("All time") { period = "All time" }
                            Button("Previous week") { period = "This week"; model.shiftWeek(-1) }
                            Button("Next week") { period = "This week"; model.shiftWeek(1) }
                        } label: {
                            Text(period == "All time" ? period : "\(model.weekOffset == 0 ? "This week" : "Week") · \(model.weekLabel)")
                                .font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary)
                        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    }
                    Spacer(minLength: 10)
                    VStack(alignment: .trailing, spacing: 8) {
                        Text(timeTotal(app.duration(in: interval, projectID: project.id, now: now))).font(TimelyStyle.font(23, .medium))
                        Text(sessionCount(sessions(project.id))).font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary)
                    }
                }.frame(height: 80, alignment: .top)
                VStack(spacing: 32) {
                    ForEach(days(project.id), id: \.self) { day in
                        SessionDayGroup(model: model, app: app, day: day, projectID: project.id, compact: compact, collapsible: false, now: now)
                    }
                }.padding(.top, 29)
                if sessions(project.id).isEmpty {
                    ContentUnavailableView("No Sessions", systemImage: "clock", description: Text("Start a timer or add a session for this project.")).padding(.top, 40)
                }
            }
        } else {
            ContentUnavailableView("No Projects", systemImage: "folder", description: Text("Create a project to see its history."))
        }
    }
    private var interval: DateInterval? { period == "All time" ? nil : model.week }
    private func sessions(_ id: UUID) -> [Session] {
        app.ledger.sessions.filter { $0.projectID == id && (interval == nil || ($0.start < model.week.end && ($0.stop ?? now) >= model.week.start)) }
    }
    private func days(_ id: UUID) -> [Date] {
        // Include every occupied day, including sessions that cross midnight.
        let all = sessions(id)
        var occupied = Set<Date>()
        for session in all {
            var day = model.calendar.startOfDay(for: max(session.start, interval?.start ?? session.start))
            let end = min(session.stop ?? now, interval?.end ?? now)
            repeat {
                occupied.insert(day)
                guard let next = model.calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
                day = next
            } while day < end
        }
        return occupied.sorted(by: >)
    }
}

private struct SessionDayGroup: View {
    @ObservedObject var model: JournalModel
    @ObservedObject var app: AppModel
    let day: Date
    let projectID: UUID?
    let compact: Bool
    let collapsible: Bool
    let now: Date
    private var expanded: Bool { !collapsible || model.expandedDays.contains(day) }
    private var sessions: [Session] {
        app.sessions(in: model.dayInterval(day), projectID: projectID, now: now).filter {
            model.query.isEmpty || ($0.note ?? "").localizedCaseInsensitiveContains(model.query) ||
            (app.ledger.project($0.projectID)?.name ?? "").localizedCaseInsensitiveContains(model.query)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            Button {
                if collapsible {
                    if expanded { model.expandedDays.remove(day) } else { model.expandedDays.insert(day) }
                }
            } label: {
                HStack(spacing: 14) {
                    if !expanded { Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(TimelyStyle.secondary) }
                    Text(dayTitle).font(TimelyStyle.font(expanded ? 17 : 14, expanded ? .semibold : .medium))
                    Text(day.formatted(projectID == nil && expanded ? .dateTime.weekday(.wide).month(.abbreviated).day() : .dateTime.month(.abbreviated).day()))
                        .font(TimelyStyle.font(expanded ? 12 : 11)).foregroundStyle(TimelyStyle.secondary)
                    Spacer()
                    Text(timeTotal(app.duration(in: model.dayInterval(day), projectID: projectID, now: now)))
                        .font(TimelyStyle.font(expanded ? 16 : 14, .semibold))
                }.frame(height: expanded ? 27 : 50).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("\(expanded ? "Collapse" : "Expand") \(dayTitle)")
            if expanded {
                VStack(spacing: 0) {
                    ForEach(sessions) { session in
                        JournalSessionRow(session: session, project: app.ledger.project(session.projectID), color: app.projectColor(session.projectID),
                                          compact: compact, projectView: projectID != nil, now: now,
                                          edit: { model.sessionSelection = session.id; model.sheet = .edit(session) },
                                          stop: { model.toggle(session.projectID) },
                                          delete: {
                                              do { try app.commit { try $0.deleteSession(session.id) } }
                                              catch { model.errorMessage = error.localizedDescription }
                                          })
                        if session.id != sessions.last?.id { TimelyDivider().padding(.leading, 22) }
                    }
                    if sessions.isEmpty { Text("No sessions on this day.").foregroundStyle(TimelyStyle.secondary).padding(.vertical, 30) }
                }.padding(.top, projectID == nil ? 15 : 9)
                if collapsible { Color.clear.frame(height: 26) }
            }
        }
    }
    private var dayTitle: String {
        if model.calendar.isDateInToday(day) { return "Today" }
        if model.calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide))
    }
}

private struct JournalSessionRow: View {
    let session: Session
    let project: Project?
    let color: Color
    let compact: Bool
    let projectView: Bool
    let now: Date
    let edit: () -> Void
    let stop: () -> Void
    let delete: () -> Void
    private var running: Bool { session.stop == nil }
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 14) {
                ProjectDot(color: color)
                Button {
                    if !running { edit() }
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(projectView ? (session.note?.isEmpty == false ? session.note ?? "" : project?.name ?? "Session") : project?.name ?? "Project")
                            .font(TimelyStyle.font(13, .medium)).foregroundStyle(TimelyStyle.primary).lineLimit(1)
                        if compact {
                            Text(range).font(TimelyStyle.font(10)).foregroundStyle(running ? Color.accentColor : TimelyStyle.secondary)
                        } else {
                            Text(projectView ? (running ? "Tracking now" : project?.name ?? "") : session.note ?? "")
                                .font(TimelyStyle.font(11)).foregroundStyle(running && projectView ? Color.accentColor : TimelyStyle.secondary).lineLimit(1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Edit session")
                if !compact {
                    Text(range).font(TimelyStyle.font(11))
                        .foregroundStyle(running ? Color.accentColor : TimelyStyle.secondary)
                        .frame(width: geometry.size.width / 3, alignment: .leading)
                }
                Text(timeTotal((session.stop ?? now).timeIntervalSince(session.start), seconds: running || Int((session.stop ?? now).timeIntervalSince(session.start)) % 60 != 0))
                    .font(TimelyStyle.font(13, .medium)).monospacedDigit().frame(minWidth: compact ? 70 : 110, alignment: .trailing)
                if running {
                    Button(action: stop) { Image(systemName: "stop.fill").font(.system(size: 11)).foregroundStyle(Color.accentColor).frame(width: 25, height: 30) }
                        .buttonStyle(.plain).accessibilityLabel("Stop Timer")
                } else {
                    Menu {
                        Button("Edit Session…", action: edit)
                        Button("Delete Session", role: .destructive, action: delete)
                    } label: { Image(systemName: "ellipsis").font(.system(size: 14)).frame(width: 25, height: 30) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .tint(TimelyStyle.secondary).foregroundStyle(TimelyStyle.secondary).accessibilityLabel("Session actions")
                }
            }.frame(height: projectView ? 60 : 56)
        }.frame(height: projectView ? 60 : 56)
    }
    private var range: String {
        let start = session.start.formatted(.dateTime.hour().minute())
        return "\(start) – \(session.stop.map { $0.formatted(.dateTime.hour().minute()) } ?? "Now")"
    }
}

struct TimelyDivider: View {
    var body: some View { Rectangle().fill(TimelyStyle.separator).frame(height: 0.5) }
}

func sessionCount(_ sessions: [Session]) -> String {
    "\(sessions.count) \(sessions.count == 1 ? "session" : "sessions")\(sessions.contains { $0.stop == nil } ? " · including active" : "")"
}

struct WindowProjectPicker: View {
    @StateObject private var model: PickerModel
    let app: AppModel
    @Environment(\.dismiss) private var dismiss
    init(app: AppModel) {
        self.app = app
        _model = StateObject(wrappedValue: PickerModel(app: app, message: nil))
    }
    var body: some View {
        ProjectPicker(model: model, app: app).onAppear { model.dismiss = { dismiss() } }
    }
}

/// Native window controls remain functional while content extends into the title bar.
private struct WindowChrome: NSViewRepresentable {
    let compact: Bool
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                guard let button = window.standardWindowButton(kind) else { continue }
                button.isHidden = compact
            }
        }
    }
}

struct TimelySettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("timelyAccent") private var accent = "007AFF"
    @AppStorage("timelyAppearance") private var appearance = "System"
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Settings").font(TimelyStyle.font(23, .semibold))
            Picker("Appearance", selection: $appearance) {
                ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
            }
            HStack {
                Text("Accent color")
                Spacer()
                ForEach(TimelyStyle.palette, id: \.self) { hex in
                    Button { accent = hex } label: {
                        Circle().fill(TimelyStyle.color(hex)).frame(width: 24, height: 24)
                            .overlay { if hex == accent { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) } }
                    }.buttonStyle(.plain).accessibilityLabel("\(TimelyStyle.colorName(hex)) accent")
                }
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(28).frame(width: 390)
    }
}

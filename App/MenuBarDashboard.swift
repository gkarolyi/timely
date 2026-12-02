import SwiftUI
import TimelyCore

struct MenuBarDashboard: View {
    @ObservedObject var app: AppModel
    let openDashboard: () -> Void
    let showFloatingTimer: () -> Void
    let chooseProject: () -> Void
    @State private var error: String?
    @AppStorage("timelyAccent") private var accent = "007AFF"
    @AppStorage("timelyAppearance") private var appearance = "System"

    private var recentProjects: [Project] {
        var seen = Set<UUID>()
        let recent = app.ledger.sessions.sorted { $0.start > $1.start }.compactMap { session -> Project? in
            guard session.projectID != app.ledger.active?.projectID, seen.insert(session.projectID).inserted else { return nil }
            return app.ledger.project(session.projectID)
        }
        return Array((recent + app.ledger.projects.filter { !seen.contains($0.id) && $0.id != app.ledger.active?.projectID }).prefix(app.ledger.active == nil ? 3 : 2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let active = app.ledger.active {
                Button(action: chooseProject) {
                    HStack(spacing: 8) {
                        ProjectDot(color: app.projectColor(active.projectID))
                        Text(app.ledger.project(active.projectID)?.name ?? "Project").font(TimelyStyle.font(14, .medium))
                    }
                }.buttonStyle(.plain)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(elapsedLabel(context.date.timeIntervalSince(active.start)))
                        .font(TimelyStyle.font(36, .light)).monospacedDigit()
                }.padding(.top, 16)
                Text(active.note ?? "Add a description in the dashboard")
                    .font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary).lineLimit(1).padding(.top, 5)
                Button { run(nil) } label: {
                    HStack(spacing: 8) { Image(systemName: "stop.fill").font(.system(size: 9)); Text("Stop timer") }
                        .font(TimelyStyle.font(12, .medium)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain).accessibilityLabel("Stop Timer").padding(.top, 20)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No timer running").font(TimelyStyle.font(16, .semibold))
                    Text("Pick up where you left off.").font(TimelyStyle.font(12)).foregroundStyle(TimelyStyle.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            Text("Recent projects").font(TimelyStyle.font(11)).foregroundStyle(TimelyStyle.secondary)
                .padding(.top, app.ledger.active == nil ? 32 : 24).padding(.bottom, 9)
            ForEach(recentProjects) { project in
                Button { run(project.id) } label: {
                    HStack(spacing: 8) {
                        ProjectDot(color: app.projectColor(project.id), size: 5)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(project.name).font(TimelyStyle.font(12, .medium)).foregroundStyle(TimelyStyle.primary).lineLimit(1)
                            Text(subtitle(project, now: Date())).font(TimelyStyle.font(11)).foregroundStyle(TimelyStyle.secondary)
                        }
                        Spacer(minLength: 8)
                        if app.ledger.active == nil && project.id == recentProjects.first?.id {
                            Label("Resume", systemImage: "play.fill").font(TimelyStyle.font(10, .medium))
                                .padding(.horizontal, 10).padding(.vertical, 6).foregroundStyle(.white)
                                .background(Color.accentColor, in: Capsule())
                        } else {
                            Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(Color.accentColor).frame(width: 24)
                        }
                    }.frame(height: 58).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Start \(project.name)")
            }
            if recentProjects.isEmpty {
                Button("Choose or create a project…", action: chooseProject)
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor).padding(.vertical, 20)
            }
            Spacer(minLength: 14)
            TimelyDivider().padding(.bottom, 10)
            footer("Open dashboard", symbol: "sidebar.left", shortcut: "⌘ D", action: openDashboard)
            footer("Show floating timer", symbol: "pip", shortcut: "⌘ ⇧ F", action: showFloatingTimer)
            if let error { Text(error).font(.caption).foregroundStyle(.red).padding(.top, 8) }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .padding(20).frame(width: 352, height: 464)
        .foregroundStyle(TimelyStyle.primary).background(TimelyStyle.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("Timer menu")
        .tint(TimelyStyle.color(accent))
        .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
    }

    private func footer(_ title: String, symbol: String, shortcut: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13)).frame(width: 16)
                Text(title).font(TimelyStyle.font(12))
                Spacer()
                Text(shortcut).font(TimelyStyle.font(11)).foregroundStyle(TimelyStyle.secondary)
            }.frame(height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title)
    }

    private func subtitle(_ project: Project, now: Date) -> String {
        if app.ledger.active == nil && project.id == recentProjects.first?.id,
           let last = app.ledger.sessions.filter({ $0.projectID == project.id }).max(by: { $0.start < $1.start }) {
            return "Last session · \(timeTotal((last.stop ?? now).timeIntervalSince(last.start)))"
        }
        return "\(timeTotal(app.duration(in: Calendar.current.dateInterval(of: .day, for: now), projectID: project.id, now: now))) today"
    }

    private func run(_ id: UUID?) {
        do {
            try app.commit {
                if let id { try $0.start(id, at: .now) } else { try $0.stop(at: .now) }
            }
        } catch { self.error = error.localizedDescription }
    }
}

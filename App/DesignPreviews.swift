#if DEBUG
import SwiftUI
import TimelyCore

@MainActor
enum DesignFixture {
    static func app() -> AppModel {
        var ledger = Ledger()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            (calendar.date(byAdding: .day, value: day, to: today) ?? today).addingTimeInterval(Double(hour * 3600 + minute * 60))
        }
        do {
            let studio = try ledger.createProject("Studio website", colorHex: "007AFF")
            let brand = try ledger.createProject("Brand exploration", colorHex: "AF52DE")
            let admin = try ledger.createProject("Admin & planning", colorHex: "FF9500")
            try ledger.addSession(projectID: studio, start: date(-2, 9), stop: date(-2, 9, 36), note: "Project kickoff")
            try ledger.addSession(projectID: studio, start: date(-2, 10), stop: date(-2, 11, 10), note: "Content structure")
            try ledger.addSession(projectID: studio, start: date(-1, 10), stop: date(-1, 10, 40), note: "Design review")
            try ledger.addSession(projectID: studio, start: date(-1, 14, 10), stop: date(-1, 15, 42), note: "Homepage wireframes")
            try ledger.addSession(projectID: admin, start: date(0, 7, 30), stop: date(0, 8), note: "Email & invoices")
            try ledger.addSession(projectID: brand, start: date(0, 8, 10), stop: date(0, 9), note: "Moodboard")
            try ledger.addSession(projectID: admin, start: date(0, 9, 1), stop: date(0, 9, 45), note: "Weekly planning")
            try ledger.addSession(projectID: brand, start: date(0, 10), stop: date(0, 11, 20), note: "Visual direction")
            try ledger.addSession(projectID: studio, start: date(0, 11, 30), stop: date(0, 13, 23).addingTimeInterval(24), note: "Responsive layouts")
            try ledger.start(studio, at: Date().addingTimeInterval(-5076))
            if let active = ledger.active { try ledger.setNote(active.id, note: "Homepage explorations") }
        } catch { assertionFailure(error.localizedDescription) }
        return AppModel(previewLedger: ledger)
    }
}

struct DesignPreview: View {
    @StateObject private var app: AppModel
    @StateObject private var model: JournalModel
    let width: CGFloat
    let height: CGFloat
    init(mode: JournalModel.Mode = .overview, width: CGFloat = 1120, height: CGFloat = 800) {
        let app = DesignFixture.app()
        let model = JournalModel(app: app)
        model.setMode(mode)
        _app = StateObject(wrappedValue: app)
        _model = StateObject(wrappedValue: model)
        self.width = width
        self.height = height
    }
    var body: some View { JournalView(model: model, app: app).frame(width: width, height: height) }
}

#Preview("Overview") { DesignPreview() }
#Preview("By day") { DesignPreview(mode: .byDay) }
#Preview("By project") { DesignPreview(mode: .allTime) }
#Preview("Compact day") { DesignPreview(mode: .byDay, width: 480, height: 760) }
#Preview("Dark overview") { DesignPreview().preferredColorScheme(.dark) }
#Preview("Menu bar") {
    MenuBarDashboard(app: DesignFixture.app(), openDashboard: {}, showFloatingTimer: {}, chooseProject: {})
}
#Preview("Floating timer") { FloatingTimerView(app: DesignFixture.app(), hide: {}) }
#endif

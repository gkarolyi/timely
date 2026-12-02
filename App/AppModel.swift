import AppKit
import SwiftUI
import TimelyCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var ledger = Ledger()
    private var store: TrackingStore?
    private(set) var loadError: Error?

    init() {
        do {
            #if DEBUG
            let testPath = ProcessInfo.processInfo.environment["TIMELY_TEST_LEDGER_PATH"]
            let url = try testPath.map { URL(fileURLWithPath: $0) } ?? LedgerFile.localURL()
            #else
            let url = try LedgerFile.localURL()
            #endif
            let store = try TrackingStore(url: url)
            self.store = store
            ledger = store.ledger
        } catch {
            loadError = error
        }
    }

    #if DEBUG
    private var previewOnly = false

    init(previewLedger: Ledger) {
        ledger = previewLedger
        previewOnly = true
    }
    #endif

    func commit(_ change: (inout Ledger) throws -> Void) throws {
        #if DEBUG
        if previewOnly {
            var candidate = ledger
            try change(&candidate)
            ledger = candidate
            return
        }
        #endif
        guard var transaction = store else { throw loadError ?? TrackingError.invalidStore }
        guard try transaction.commit(change) else { return }
        store = transaction
        ledger = transaction.ledger
    }
}

@MainActor
final class PickerModel: ObservableObject {
    enum Choice: Hashable {
        case project(UUID, String), create(String), stop

        var title: String {
            switch self {
            case let .project(_, name): return name
            case let .create(name): return "Create “\(name)” and Start"
            case .stop: return "Stop Tracking"
            }
        }
    }

    @Published var query = "" { didSet { selection = defaultSelection } }
    @Published var selection = 0
    private var defaultSelection: Int {
        Ledger.trimmed(query).isEmpty && app.ledger.active != nil ? -1 : 0
    }
    @Published var message: String?
    let app: AppModel
    var dismiss: () -> Void = {}

    init(app: AppModel, message: String?) {
        self.app = app
        self.message = message ?? app.loadError?.localizedDescription
        self.selection = app.ledger.active == nil ? 0 : -1
    }

    var choices: [Choice] {
        let name = Ledger.trimmed(query)
        var choices: [Choice] = []
        if name.isEmpty {
            var seen = Set<UUID>()
            let recentIDs = app.ledger.sessions.sorted { $0.start > $1.start }.compactMap { session -> UUID? in
                guard session.projectID != app.ledger.active?.projectID, seen.insert(session.projectID).inserted else { return nil }
                return session.projectID
            }
            choices += recentIDs.compactMap { id in
                app.ledger.project(id).map { .project($0.id, $0.name) }
            }
        } else {
            choices = app.ledger.matching(name)
                .filter { $0.id != app.ledger.active?.projectID }
                .map { .project($0.id, $0.name) }
            if app.ledger.exactMatch(name) == nil { choices.append(.create(name)) }
        }
        return choices
    }

    func move(_ delta: Int) {
        selection = max(defaultSelection, min(choices.count - 1, selection + delta))
    }

    func confirm() {
        if selection == -1, app.ledger.active != nil {
            run(.stop)
            return
        }
        let options = choices
        if options.indices.contains(selection) { run(options[selection]) }
    }

    func run(_ choice: Choice) {
        do {
            let now = Date()
            try app.commit { ledger in
                switch choice {
                case let .project(id, _): try ledger.start(id, at: now)
                case let .create(name): try ledger.createAndStart(name, at: now)
                case .stop: try ledger.stop(at: now)
                }
            }
            dismiss()
        } catch { message = error.localizedDescription }
    }
}

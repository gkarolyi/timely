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
            let url = try LedgerFile.localURL()
            let store = try TrackingStore(url: url)
            self.store = store
            ledger = store.ledger
        } catch {
            loadError = error
        }
    }

    func commit(_ change: (inout Ledger) throws -> Void) throws {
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

    @Published var query = "" { didSet { selection = 0 } }
    @Published var selection = 0
    @Published var message: String?
    let app: AppModel
    var dismiss: () -> Void = {}

    init(app: AppModel, message: String?) {
        self.app = app
        self.message = message ?? app.loadError?.localizedDescription
    }

    var choices: [Choice] {
        let name = Ledger.trimmed(query)
        var choices = app.ledger.matching(name).map { Choice.project($0.id, $0.name) }
        if !name.isEmpty, app.ledger.exactMatch(name) == nil { choices.append(.create(name)) }
        if app.ledger.active != nil { choices.append(.stop) }
        return choices
    }

    func move(_ delta: Int) {
        selection = max(0, min(choices.count - 1, selection + delta))
    }

    func confirm() {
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

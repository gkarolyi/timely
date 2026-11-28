import Foundation

public struct Project: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
}

public struct Session: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var projectID: UUID
    public var start: Date
    public var stop: Date?
}

public enum TrackingError: LocalizedError {
    case invalidName, duplicateName, unknownProject, unknownSession, invalidRange, invalidStore

    public var errorDescription: String? {
        switch self {
        case .invalidName: return "Enter a project name."
        case .duplicateName: return "A project with that name already exists."
        case .unknownProject: return "That project couldn’t be found."
        case .unknownSession: return "That completed session couldn’t be found."
        case .invalidRange: return "Stop time can’t be earlier than start time."
        case .invalidStore: return "The Timely data file is invalid or uses an unsupported version."
        }
    }
}

public struct Ledger: Codable, Equatable, Sendable {
    private var version = 1
    public private(set) var projects: [Project] = []
    public private(set) var sessions: [Session] = []
    public var active: Session? { sessions.first { $0.stop == nil } }

    public init() {}

    public static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func key(_ name: String) -> String {
        trimmed(name).folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    public func project(_ id: UUID) -> Project? { projects.first { $0.id == id } }

    public func exactMatch(_ query: String) -> Project? {
        projects.first { Self.key($0.name) == Self.key(query) }
    }

    private func checkedName(_ input: String, excluding id: UUID? = nil) throws -> String {
        let name = Self.trimmed(input)
        guard !name.isEmpty else { throw TrackingError.invalidName }
        guard !(projects.contains { $0.id != id && Self.key($0.name) == Self.key(name) }) else {
            throw TrackingError.duplicateName
        }
        return name
    }

    public mutating func createAndStart(_ input: String, at now: Date) throws {
        let newProject = Project(id: UUID(), name: try checkedName(input))
        var candidate = self
        candidate.projects.append(newProject)
        try candidate.start(newProject.id, at: now)
        self = candidate
    }

    public mutating func start(_ id: UUID, at now: Date) throws {
        guard project(id) != nil else { throw TrackingError.unknownProject }
        guard active?.projectID != id else { return }
        try stop(at: now)
        sessions.append(Session(id: UUID(), projectID: id, start: now, stop: nil))
    }

    public mutating func stop(at now: Date) throws {
        guard let index = sessions.firstIndex(where: { $0.stop == nil }) else { return }
        guard now >= sessions[index].start else { throw TrackingError.invalidRange }
        sessions[index].stop = now
    }

    public mutating func rename(_ id: UUID, to input: String) throws {
        guard let index = projects.firstIndex(where: { $0.id == id }) else { throw TrackingError.unknownProject }
        projects[index].name = try checkedName(input, excluding: id)
    }

    public mutating func edit(_ id: UUID, projectID: UUID, start: Date, stop: Date) throws {
        guard let index = sessions.firstIndex(where: { $0.id == id && $0.stop != nil }) else {
            throw TrackingError.unknownSession
        }
        guard project(projectID) != nil else { throw TrackingError.unknownProject }
        guard stop >= start else { throw TrackingError.invalidRange }
        sessions[index] = Session(id: id, projectID: projectID, start: start, stop: stop)
    }

    public func matching(_ query: String) -> [Project] {
        let input = Self.key(query)
        guard !input.isEmpty else { return [] }
        let needle = Array(input)
        func score(_ project: Project) -> (Int, Int, Int)? {
            let name = Self.key(project.name)
            if name == input { return (0, 0, 0) }
            if name.hasPrefix(input) { return (1, name.count, 0) }
            var matched = 0
            var first = 0
            for (index, character) in name.enumerated() where character == needle[matched] {
                if matched == 0 { first = index }
                matched += 1
                if matched == needle.count { return (2, index - first, first) }
            }
            return nil
        }
        return projects.compactMap { project in score(project).map { (project, $0) } }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                return Self.key(lhs.0.name) < Self.key(rhs.0.name)
            }.map { $0.0 }
    }

    fileprivate func validate() throws {
        let ids = Set(projects.map(\.id))
        guard version == 1, ids.count == projects.count,
              Set(projects.map { Self.key($0.name) }).count == projects.count,
              projects.allSatisfy({ !$0.name.isEmpty && Self.trimmed($0.name) == $0.name }),
              Set(sessions.map(\.id)).count == sessions.count,
              sessions.filter({ $0.stop == nil }).count <= 1,
              sessions.allSatisfy({ ids.contains($0.projectID) && ($0.stop ?? $0.start) >= $0.start }) else {
            throw TrackingError.invalidStore
        }
    }
}

public enum LedgerFile {
    public static func localURL() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: true)
            .appendingPathComponent("Timely/ledger.json")
    }

    public static func read(at url: URL) throws -> Ledger {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return Ledger() }
        let ledger = try JSONDecoder().decode(Ledger.self, from: data)
        try ledger.validate()
        return ledger
    }

    public static func write(_ ledger: Ledger, at url: URL) throws {
        try ledger.validate()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(ledger).write(to: url, options: .atomic)
    }
}

/// The app is the only writer; the widget reads the atomically replaced file.
public struct TrackingStore {
    public private(set) var ledger: Ledger
    private let url: URL

    public init(url: URL) throws {
        self.url = url
        ledger = try LedgerFile.read(at: url)
    }

    @discardableResult
    public mutating func commit(_ change: (inout Ledger) throws -> Void) throws -> Bool {
        var candidate = ledger
        try change(&candidate)
        guard candidate != ledger else { return false }
        try LedgerFile.write(candidate, at: url)
        ledger = candidate
        return true
    }
}

public enum Quicklink: Equatable {
    case start(UUID?), invalidProject, stop, journal

    public init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "interval", parts.path.isEmpty || parts.path == "/",
              parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        switch parts.host?.lowercased() {
        case "start":
            let ids = (parts.queryItems ?? []).filter { $0.name == "project" }
            if ids.isEmpty { self = .start(nil) }
            else if ids.count == 1, let value = ids.first?.value, let id = UUID(uuidString: value) { self = .start(id) }
            else { self = .invalidProject }
        case "stop": self = .stop
        case "journal": self = .journal
        default: return nil
        }
    }

    public static func startURL(_ id: UUID) -> String { "interval://start?project=\(id.uuidString)" }
}

public func elapsedLabel(_ duration: TimeInterval) -> String {
    let seconds = Int(max(0, duration).rounded(.down))
    return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
}

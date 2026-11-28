import Foundation

public struct Summary: Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let projectID: UUID
        public let day: Date?
    }

    public let id: ID
    public let name: String
    public let duration: TimeInterval
}

public extension Ledger {
    func summaries(byDay: Bool, calendar: Calendar = .current) -> [Summary] {
        var totals: [Summary.ID: TimeInterval] = [:]
        if !byDay {
            for project in projects { totals[.init(projectID: project.id, day: nil)] = 0 }
        }
        for session in sessions {
            guard let stop = session.stop else { continue }
            if !byDay {
                totals[.init(projectID: session.projectID, day: nil), default: 0] += stop.timeIntervalSince(session.start)
                continue
            }
            var cursor = session.start
            repeat {
                guard let day = calendar.dateInterval(of: .day, for: cursor), day.end > cursor else { break }
                let end = min(stop, day.end)
                totals[.init(projectID: session.projectID, day: day.start), default: 0] += end.timeIntervalSince(cursor)
                cursor = end
            } while cursor < stop
        }
        return totals.compactMap { id, duration in
            project(id.projectID).map { Summary(id: id, name: $0.name, duration: duration) }
        }.sorted {
            if let left = $0.id.day, let right = $1.id.day, left != right { return left > right }
            if !byDay, $0.duration != $1.duration { return $0.duration > $1.duration }
            let order = $0.name.localizedStandardCompare($1.name)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.id.projectID.uuidString < $1.id.projectID.uuidString
        }
    }

    func completedSessions(for summary: Summary.ID, calendar: Calendar = .current) -> [Session] {
        let day = summary.day.flatMap { calendar.dateInterval(of: .day, for: $0) }
        return sessions.filter { session in
            guard session.projectID == summary.projectID, let stop = session.stop else { return false }
            guard let day else { return true }
            if session.start == stop { return session.start >= day.start && session.start < day.end }
            return session.start < day.end && stop > day.start
        }.sorted {
            if $0.start != $1.start { return $0.start > $1.start }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}

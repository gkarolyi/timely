import Foundation
import TimelyCore
import XCTest
import Testing

struct DesignMetadataTests {
    @Test func legacyLedgerLoadsWithoutNewMetadata() throws {
        let id = UUID().uuidString
        let sessionID = UUID().uuidString
        let json = """
        {"version":1,"projects":[{"id":"\(id)","name":"Legacy"}],
        "sessions":[{"id":"\(sessionID)","projectID":"\(id)","start":0,"stop":60}]}
        """
        let ledger = try JSONDecoder().decode(Ledger.self, from: Data(json.utf8))
        #expect(ledger.sessions.count == 1)
        #expect(ledger.projects.first?.colorHex == nil)
        #expect(ledger.sessions.first?.note == nil)
    }

    @Test func descriptionsAndColorsPersistThroughEditingAndCSV() throws {
        var ledger = Ledger()
        let id = try ledger.createProject("Studio", colorHex: "AF52DE")
        let start = Date(timeIntervalSinceReferenceDate: 100)
        try ledger.addSession(projectID: id, start: start, stop: start.addingTimeInterval(60), note: "Layout, review")
        let session = try #require(ledger.sessions.first)
        try ledger.edit(session.id, projectID: id, start: start, stop: start.addingTimeInterval(120))
        #expect(ledger.sessions.first?.note == "Layout, review")
        try ledger.setColor(id, hex: "34C759")
        let decoded = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
        #expect(decoded.projects.first?.colorHex == "34C759")
        #expect(decoded.sessions.first?.note == "Layout, review")
        let csv = ledger.timeScribeCSV()
        var imported = Ledger()
        try imported.importTimeScribeCSV(csv)
        #expect(imported.sessions.first?.note == "Layout, review")
    }

    @Test func newProjectDoesNotInterruptRunningTimerAndInvalidSessionIsAtomic() throws {
        var ledger = Ledger()
        try ledger.createAndStart("Running", at: Date(timeIntervalSinceReferenceDate: 0))
        let active = ledger.active
        let id = try ledger.createProject("New project")
        #expect(ledger.active == active)
        let before = ledger
        #expect(throws: TrackingError.self) {
            try ledger.addSession(projectID: id, start: Date(timeIntervalSinceReferenceDate: 60),
                                  stop: Date(timeIntervalSinceReferenceDate: 0), note: "")
        }
        #expect(ledger == before)
    }
}


struct SessionDeletionTests {
    @Test func deletionPersistsAndPreservesOtherSessionsAndProjects() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("ledger.json")
        var store = try TrackingStore(url: url)
        let start = Date(timeIntervalSince1970: 1_750_000_000)
        try store.commit { try $0.createAndStart("Project", at: start) }
        let deleted = try #require(store.ledger.active)
        try store.commit { try $0.stop(at: start.addingTimeInterval(60)) }
        try store.commit { try $0.start(deleted.projectID, at: start.addingTimeInterval(120)) }
        let active = store.ledger.active
        let projects = store.ledger.projects
        try store.commit { try $0.deleteSession(deleted.id) }
        #expect(store.ledger.sessions.count == 1)
        #expect(store.ledger.active == active)
        #expect(store.ledger.projects == projects)
        #expect(store.ledger.summaries(byDay: false).allSatisfy { $0.duration == 0 })
        #expect(try TrackingStore(url: url).ledger == store.ledger)
    }

    @Test func deletingUnknownOrRunningSessionDoesNotChangeLedger() throws {
        var ledger = Ledger()
        try ledger.createAndStart("Project", at: Date(timeIntervalSince1970: 0))
        let active = try #require(ledger.active)
        let before = ledger
        #expect(throws: TrackingError.self) { try ledger.deleteSession(active.id) }
        #expect(ledger == before)
        #expect(throws: TrackingError.self) { try ledger.deleteSession(UUID()) }
        #expect(ledger == before)
    }
}


final class TrackingTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_750_000_000)

    func testSwitchIsOneCommitAndRelaunchRestoresActiveSession() throws {
        let root = try temporaryDirectory()
        let file = root.appendingPathComponent("ledger.json")
        var store = try TrackingStore(url: file)
        try store.commit { try $0.createAndStart("Research", at: origin) }
        let research = try XCTUnwrap(store.ledger.active?.projectID)
        let studioStart = origin.addingTimeInterval(10)
        try store.commit { try $0.createAndStart(" Studio ", at: studioStart) }
        let studio = try XCTUnwrap(store.ledger.active)
        let switchTime = origin.addingTimeInterval(35.25)
        try store.commit { try $0.start(research, at: switchTime) }
        let active = try XCTUnwrap(store.ledger.active)
        XCTAssertEqual(active.projectID, research)
        XCTAssertEqual(active.start, switchTime)
        XCTAssertEqual(store.ledger.sessions.first { $0.id == studio.id }?.stop, switchTime)
        XCTAssertEqual(store.ledger.sessions.filter { $0.stop == nil }, [active])
        XCTAssertFalse(try store.commit { try $0.start(research, at: switchTime.addingTimeInterval(8)) })
        XCTAssertEqual(try TrackingStore(url: file).ledger.active, active)
        try store.commit { try $0.stop(at: switchTime.addingTimeInterval(20)) }
        XCTAssertNil(try TrackingStore(url: file).ledger.active)
    }

    func testWriteFailureDoesNotPublishTheCandidate() throws {
        let root = try temporaryDirectory()
        let folder = root.appendingPathComponent("database")
        let file = folder.appendingPathComponent("ledger.json")
        var store = try TrackingStore(url: file)
        try store.commit { try $0.createAndStart("Studio", at: origin) }
        let committed = store.ledger
        // Make the expected parent path a regular file, preserving the original ledger elsewhere.
        let backup = root.appendingPathComponent("backup")
        try FileManager.default.moveItem(at: folder, to: backup)
        try Data().write(to: folder)
        XCTAssertThrowsError(try store.commit { try $0.createAndStart("Research", at: origin.addingTimeInterval(30)) })
        XCTAssertEqual(store.ledger, committed)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: backup, to: folder)
        XCTAssertEqual(try TrackingStore(url: file).ledger, committed)
    }

    func testPickerRankingAndDuplicatePrevention() throws {
        var ledger = Ledger()
        for name in ["Sea Studio", "Studio Two", "  Studio  ", "Research"] {
            try ledger.createAndStart(name, at: origin)
        }
        XCTAssertEqual(ledger.matching(" STUDio ").map(\.name), ["Studio", "Studio Two", "Sea Studio"])
        XCTAssertEqual(ledger.matching("rsch").map(\.name), ["Research"])
        XCTAssertTrue(ledger.matching(" ").isEmpty)
        XCTAssertThrowsError(try ledger.createAndStart("studio", at: origin))
        XCTAssertEqual(ledger.projects.count, 4)
    }

    func testQuicklinksUseStableIDAndUnknownProjectDoesNotSwitch() throws {
        var ledger = Ledger()
        try ledger.createAndStart("Studio", at: origin)
        let id = try XCTUnwrap(ledger.active?.projectID)
        let link = try XCTUnwrap(URL(string: Quicklink.startURL(id)))
        try ledger.rename(id, to: "Research")
        XCTAssertEqual(Quicklink(url: link), .start(id))
        XCTAssertEqual(ledger.project(id)?.name, "Research")
        let active = ledger.active
        XCTAssertThrowsError(try ledger.start(UUID(), at: origin.addingTimeInterval(60)))
        XCTAssertEqual(ledger.active, active)
        for (link, route) in [("timely://start", Quicklink.start(nil)), ("timely://stop", .stop),
                              ("timely://journal", .journal), ("timely://start?project=bad", .invalidProject)] {
            XCTAssertEqual(Quicklink(url: try XCTUnwrap(URL(string: link))), route)
        }
    }

    func testMidnightSplitAndEdit() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 6, day: 10, hour: 23, minute: 45)))
        var ledger = Ledger()
        try ledger.createAndStart("Studio", at: start)
        let session = try XCTUnwrap(ledger.active)
        let stop = start.addingTimeInterval(1800)
        try ledger.createAndStart("Research", at: stop)
        let research = try XCTUnwrap(ledger.active?.projectID)
        let days = ledger.summaries(byDay: true, calendar: calendar)
        XCTAssertEqual(days.map(\.duration), [900, 900])
        XCTAssertEqual(days.map { $0.id.day.map { calendar.component(.day, from: $0) } }, [11, 10])
        for day in days { XCTAssertEqual(ledger.completedSessions(for: day.id, calendar: calendar).map(\.id), [session.id]) }
        XCTAssertEqual(ledger.summaries(byDay: false).map(\.duration), [1800, 0])
        XCTAssertThrowsError(try ledger.edit(session.id, projectID: research, start: stop, stop: start))
        try ledger.edit(session.id, projectID: research, start: start, stop: stop.addingTimeInterval(60))
        XCTAssertEqual(ledger.summaries(byDay: true, calendar: calendar).map(\.name), ["Research", "Research"])
        XCTAssertEqual(ledger.summaries(byDay: false).first?.duration, 1860)
    }

    func testDayBoundariesUseCalendarAcrossDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 3, day: 9)))
        let nextDay = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        var ledger = Ledger()
        try ledger.createAndStart("Studio", at: start)
        try ledger.stop(at: nextDay.addingTimeInterval(60))
        XCTAssertEqual(ledger.summaries(byDay: true, calendar: calendar).map(\.duration), [60, 23 * 3600])
    }

    func testExactDurationsAreSummedBeforeFormatting() throws {
        var ledger = Ledger()
        try ledger.createAndStart("Studio", at: origin)
        let project = try XCTUnwrap(ledger.active?.projectID)
        try ledger.stop(at: origin.addingTimeInterval(0.75))
        try ledger.start(project, at: origin.addingTimeInterval(1))
        try ledger.stop(at: origin.addingTimeInterval(1.75))
        let total = try XCTUnwrap(ledger.summaries(byDay: false).first?.duration)
        XCTAssertEqual(total, 1.5)
        XCTAssertEqual(elapsedLabel(total), "00:00:01")
        XCTAssertEqual(elapsedLabel(1458), "00:24:18")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }
}

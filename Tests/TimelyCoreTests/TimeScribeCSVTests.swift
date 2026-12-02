import Foundation
import Testing
import TimelyCore

struct TimeScribeCSVTests {
    // The complete export supplied by the user, including the running entry and breaks.
    private let fixture = """
Type,Description,Metadata,Project,"Import Source","Start Date","Start Time","End Date","End Time",Duration,"Hourly Rate (h)","Billable Amount",Currency,Paid
work,,," DA blindspot",,28/11/2026,19:35:19,,,,55.00,1.38,USD,
work,,," DA blindspot",,28/11/2026,13:22:07,28/11/2026,17:35:00,04:12:53,55.00,231.81,USD,
work,,," DA blindspot",,26/11/2026,18:42:18,26/11/2026,20:08:49,01:26:31,55.00,79.31,USD,
work,,," DA blindspot",,26/11/2026,14:52:00,26/11/2026,17:25:44,02:33:44,55.00,140.92,USD,
work,,," DA blindspot",,26/11/2026,13:57:37,26/11/2026,14:37:00,00:39:23,55.00,36.10,USD,
work,,," DA blindspot",,25/11/2026,19:07:18,25/11/2026,20:22:00,01:14:42,55.00,68.48,USD,
work,,," DA blindspot",,25/11/2026,16:08:11,25/11/2026,16:22:47,00:14:36,55.00,13.38,USD,
work,,," DA Ummon",,24/11/2026,13:16:00,24/11/2026,15:10:21,01:54:21,60.00,114.35,USD,
work,,," DA Ummon",,23/11/2026,18:39:57,23/11/2026,19:33:02,00:53:05,60.00,53.08,USD,
break,,,,,23/11/2026,18:03:17,23/11/2026,18:39:57,00:36:40,,,,
work,,," DA Ummon",,23/11/2026,16:45:19,23/11/2026,18:03:17,01:17:58,60.00,77.97,USD,
break,,,,,23/11/2026,16:11:00,23/11/2026,16:45:19,00:34:19,,,,
work,,," DA Ummon",,23/11/2026,12:31:34,23/11/2026,16:11:00,03:39:26,60.00,219.43,USD,
work,,,,,23/11/2026,00:00:00,23/11/2026,00:29:35,00:29:35,,,,
work,,," DA Ummon",,22/11/2026,19:41:04,22/11/2026,23:59:59,04:18:55,60.00,258.92,USD,
break,,,,,22/11/2026,19:25:31,22/11/2026,19:41:04,00:15:33,,,,
work,,," DA Ummon",,22/11/2026,18:02:10,22/11/2026,19:25:31,01:23:21,60.00,83.35,USD,
work,,," DA Ummon",,22/11/2026,17:50:35,22/11/2026,18:02:10,00:11:35,60.00,11.58,USD,
break,,,,,22/11/2026,16:55:27,22/11/2026,17:50:35,00:55:08,,,,
work,,," DA Ummon",,22/11/2026,13:02:43,22/11/2026,16:55:27,03:52:44,60.00,232.73,USD,
break,,,,,22/11/2026,11:31:59,22/11/2026,13:02:43,01:30:44,,,,
work,,," DA Ummon",,22/11/2026,11:09:09,22/11/2026,11:31:59,00:22:50,60.00,22.83,USD,
work,,," DA training",,21/11/2026,21:00:13,21/11/2026,23:59:59,02:59:46,60.00,179.77,USD,
work,,," DA training",,21/11/2026,19:34:36,21/11/2026,19:35:10,00:00:34,60.00,0.57,USD,
work,,,,,21/11/2026,19:03:00,21/11/2026,19:34:36,00:31:36,,,,
break,,,,,21/11/2026,18:47:49,21/11/2026,19:03:00,00:15:11,,,,
work,,," DA training",,21/11/2026,17:25:28,21/11/2026,18:47:49,01:22:21,60.00,82.35,USD,
"""

    private var zone: TimeZone { TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt }

    @Test func importsEveryWorkEntryWithExactTimestamps() throws {
        var ledger = Ledger()
        #expect(try ledger.importTimeScribeCSV(fixture, timeZone: zone) == 21)
        #expect(ledger.sessions.count == 21)
        #expect(ledger.sessions.filter { $0.stop == nil }.count == 1)
        #expect(Set(ledger.projects.map(\.name)) == Set(["DA blindspot", "DA Ummon", "DA training", "Unassigned"]))
        let calendar = Calendar(identifier: .gregorian)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = zone
        formatter.dateFormat = "dd/MM/yyyy HH:mm:ss"
        // Independent expectations from every work row in the original fixture.
        for line in fixture.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard fields[0] == "work" else { continue }
            let rawName = fields[3].replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces)
            let name = rawName.isEmpty ? "Unassigned" : rawName
            let start = try #require(formatter.date(from: fields[5] + " " + fields[6]))
            let session = try #require(ledger.sessions.first { $0.start == start })
            #expect(ledger.project(session.projectID)?.name == name)
            if fields[7].isEmpty {
                #expect(session.stop == nil)
            } else {
                let stop = try #require(formatter.date(from: fields[7] + " " + fields[8]))
                #expect(session.stop == stop)
                #expect(elapsedLabel(stop.timeIntervalSince(start)) == fields[9])
            }
        }
        #expect(ledger.sessions.filter { ledger.project($0.projectID)?.name == "Unassigned" }.count == 2)
        #expect(try ledger.importTimeScribeCSV(fixture, timeZone: zone) == 0)
    }

    @Test func exportPreservesAllSessionsAndLeavesUnsupportedColumnsBlank() throws {
        var original = Ledger()
        try original.importTimeScribeCSV(fixture, timeZone: zone)
        let csv = original.timeScribeCSV(timeZone: zone)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.count == 22)
        for line in lines.dropFirst() {
            let fields = line.components(separatedBy: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            #expect(fields.count == 14)
            for index in [1, 2, 4, 10, 11, 12, 13] { #expect(fields[index].isEmpty) }
        }
        var restored = Ledger()
        #expect(try restored.importTimeScribeCSV(csv, timeZone: zone) == 21)
        #expect(restored.timeScribeCSV(timeZone: zone) == csv)
        #expect(restored.summaries(byDay: false).map(\.duration) == original.summaries(byDay: false).map(\.duration))
    }

    @Test func runningConflictAndMalformedRowsLeaveLedgerUnchanged() throws {
        var ledger = Ledger()
        try ledger.createAndStart("Existing", at: Date(timeIntervalSince1970: 0))
        let before = ledger
        #expect(throws: TimeScribeError.self) { try ledger.importTimeScribeCSV(fixture, timeZone: zone) }
        #expect(ledger == before)
        var empty = Ledger()
        let malformed = fixture + "\nwork,,,,,bad,time,,,,,,,"
        #expect(throws: TimeScribeError.self) { try empty.importTimeScribeCSV(malformed, timeZone: zone) }
        #expect(empty == Ledger())
    }
}

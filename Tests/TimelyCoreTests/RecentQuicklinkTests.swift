import Foundation
import Testing
@testable import TimelyCore

@Test func recentProjectQuicklink() throws {
    let url = try #require(URL(string: "timely://start-recent"))
    #expect(Quicklink(url: url) == .startRecent)
    var ledger = Ledger()
    #expect(ledger.mostRecentProjectID == nil)
    let origin = Date(timeIntervalSince1970: 1_000)
    try ledger.createAndStart("First", at: origin)
    let first = try #require(ledger.active?.projectID)
    try ledger.createAndStart("Second", at: origin.addingTimeInterval(10))
    let second = try #require(ledger.active?.projectID)
    #expect(ledger.mostRecentProjectID == second)
    let running = ledger
    try ledger.start(try #require(ledger.mostRecentProjectID), at: origin.addingTimeInterval(20))
    #expect(ledger == running)
    try ledger.stop(at: origin.addingTimeInterval(30))
    #expect(ledger.mostRecentProjectID == second)
    // Editing history can change chronological order independently of array order.
    let session = try #require(ledger.sessions.first)
    try ledger.edit(session.id, projectID: first,
                    start: origin.addingTimeInterval(40), stop: origin.addingTimeInterval(50))
    #expect(ledger.mostRecentProjectID == first)
    try ledger.start(try #require(ledger.mostRecentProjectID), at: origin.addingTimeInterval(60))
    #expect(ledger.active?.projectID == first)
    try ledger.stop(at: origin.addingTimeInterval(70))
    let stopped = ledger
    try ledger.stop(at: origin.addingTimeInterval(80))
    #expect(ledger == stopped)
}

import Foundation
import XCTest
@testable import TimelyCore

final class LocalStorageTests: XCTestCase {
    func testLedgerLivesInUserApplicationSupport() throws {
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Timely/ledger.json")
        XCTAssertEqual(try LedgerFile.localURL().standardizedFileURL, expected.standardizedFileURL)
    }
}

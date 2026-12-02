import XCTest
import XCUIAutomation

final class TimelyUITests: XCTestCase {
    @MainActor
    func testFloatingTimerControlsAndVisibilityPersistence() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("timely-floating-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let app = XCUIApplication()
        app.launchEnvironment["TIMELY_TEST_LEDGER_PATH"] = file.path
        app.launch()
        app.activate()
        let journal = app.windows["Timely"]
        XCTAssertTrue(journal.waitForExistence(timeout: 10))
        let panel = app.descendants(matching: .any).matching(identifier: "Floating Timer").firstMatch
        if !panel.waitForExistence(timeout: 2) {
            app.menuBars.menuBarItems["View"].click()
            app.menuItems["Show Floating Timer"].click()
        }
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        panel.buttons["Start Timer"].click()
        let search = app.searchFields["Find or create a project"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("Floating Test Project\n")
        XCTAssertTrue(panel.buttons["Stop Timer"].waitForExistence(timeout: 5))
        XCTAssertTrue(journal.buttons["Stop Timer"].exists)
        panel.buttons["Stop Timer"].click()
        XCTAssertTrue(panel.buttons["Start Timer"].waitForExistence(timeout: 5))
        XCTAssertTrue(journal.buttons["Start Timer"].exists)
        panel.buttons["Start Timer"].click()
        XCTAssertTrue(panel.buttons["Stop Timer"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        XCTAssertTrue(panel.buttons["Stop Timer"].waitForExistence(timeout: 5))
        panel.buttons["Stop Timer"].click()
        let attachment = XCTAttachment(screenshot: panel.screenshot())
        attachment.name = "Floating Timer"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.activate()
        app.menuBars.menuBarItems["View"].click()
        app.menuItems["Hide Floating Timer"].click()
        XCTAssertFalse(panel.exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(journal.waitForExistence(timeout: 10))
        XCTAssertFalse(panel.exists)
        app.terminate()
    }

    @MainActor
    func testCaptureMainWindow() throws {
        let app = XCUIApplication()
        app.launch()
        app.activate()

        let window = app.windows["Timely"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "Timely’s main window did not appear.")
        XCTAssertTrue(window.buttons["Start Timer"].exists || window.buttons["Stop Timer"].exists)

        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "Timely Main Window"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testStartAndStopWithIsolatedLedger() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("timely-ui-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let app = XCUIApplication()
        app.launchEnvironment["TIMELY_TEST_LEDGER_PATH"] = file.path
        app.launch()
        let window = app.windows["Timely"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        window.buttons["Start Timer"].click()
        let search = app.searchFields["Find or create a project"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("UI Test Project\n")
        XCTAssertTrue(window.buttons["Stop Timer"].waitForExistence(timeout: 5))
        app.activate()
        let running = XCTAttachment(screenshot: window.screenshot())
        running.name = "Timely Running Timer"
        running.lifetime = .keepAlways
        add(running)
        window.buttons["Stop Timer"].click()
        XCTAssertTrue(window.buttons["Start Timer"].waitForExistence(timeout: 5))
        let allTime = window.radioButtons["All Time"]
        XCTAssertTrue(allTime.waitForExistence(timeout: 5))
        allTime.click()
        XCTAssertTrue(window.staticTexts["Project Totals"].waitForExistence(timeout: 5))
        window.radioButtons["By Day"].click()
        XCTAssertTrue(window.staticTexts["Journal"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.staticTexts["UI Test Project"].waitForExistence(timeout: 5))
        window.buttons["View and edit sessions for UI Test Project"].click()
        XCTAssertTrue(window.staticTexts["Edit Session"].waitForExistence(timeout: 5))
        let startPhrase = window.textFields["Start natural language date and time"]
        XCTAssertTrue(startPhrase.waitForExistence(timeout: 5))
        startPhrase.click()
        startPhrase.typeText("tomorrow at 25:99")
        XCTAssertFalse(window.buttons["Save"].isEnabled)
        startPhrase.typeKey("a", modifierFlags: .command)
        startPhrase.typeText("12:00am today")
        XCTAssertTrue(window.buttons["Save"].isEnabled)
        window.buttons["Save"].click()
        XCTAssertFalse(window.staticTexts["Edit Session"].waitForExistence(timeout: 2))
        app.activate()
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "Timely By Day"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    @MainActor
    func testCompactJournalWithMultipleDays() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("timely-layout-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let projectID = UUID().uuidString
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let sessions: [[String: Any]] = (0..<3).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let start = day.addingTimeInterval(3600).timeIntervalSinceReferenceDate
            return ["id": UUID().uuidString, "projectID": projectID, "start": start, "stop": start + 1800]
        }
        let ledger: [String: Any] = [
            "version": 1,
            "projects": [["id": projectID, "name": "Layout Project"]],
            "sessions": sessions
        ]
        try JSONSerialization.data(withJSONObject: ledger).write(to: file)
        let app = XCUIApplication()
        app.launchEnvironment["TIMELY_TEST_LEDGER_PATH"] = file.path
        app.launch()
        app.activate()
        let window = app.windows["Timely"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        window.radioButtons["By Day"].click()
        XCTAssertTrue(window.staticTexts["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.staticTexts["Yesterday"].exists)
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "Timely Compact Journal"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }

    @MainActor
    func testOpenSessionEditor() throws {
        let app = XCUIApplication()
        app.launch()
        app.activate()
        let window = app.windows["Timely"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))

        let editSummary = window.buttons.matching(
            NSPredicate(format: "label BEGINSWITH %@", "View and edit sessions for ")
        ).firstMatch
        guard editSummary.waitForExistence(timeout: 3) else {
            throw XCTSkip("No journal summaries are available.")
        }
        editSummary.click()
        if !window.staticTexts["Edit Session"].waitForExistence(timeout: 2) {
            let editSession = window.buttons["Edit session"].firstMatch
            XCTAssertTrue(editSession.waitForExistence(timeout: 5))
            editSession.click()
        }
        XCTAssertTrue(window.staticTexts["Edit Session"].waitForExistence(timeout: 5))

        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "Timely Session Editor"
        attachment.lifetime = .keepAlways
        add(attachment)
        window.buttons["Cancel"].click()
    }
}

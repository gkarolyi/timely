import XCTest
import XCUIAutomation

final class TimelyUITests: XCTestCase {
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
        window.buttons["Cancel"].click()
        app.activate()
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "Timely By Day"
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

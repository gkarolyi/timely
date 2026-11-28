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
        let editSession = window.buttons["Edit session"].firstMatch
        XCTAssertTrue(editSession.waitForExistence(timeout: 5))
        editSession.click()
        XCTAssertTrue(window.staticTexts["Edit Session"].waitForExistence(timeout: 5))

        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "Timely Session Editor"
        attachment.lifetime = .keepAlways
        add(attachment)
        window.buttons["Cancel"].click()
    }
}

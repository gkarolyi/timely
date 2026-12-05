import XCTest
import XCUIAutomation

final class TimelyUITests: XCTestCase {
    @MainActor
    private func launch(width: Int = 1120, height: Int = 800, populated: Bool = true) throws -> (XCUIApplication, URL) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("timely-ui-\(UUID().uuidString).json")
        if populated {
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let studio = UUID().uuidString, brand = UUID().uuidString, admin = UUID().uuidString
            func session(_ project: String, day: Int, hour: Int, minutes: Int, duration: Double, note: String) -> [String: Any] {
                let date = (calendar.date(byAdding: .day, value: day, to: today) ?? today).addingTimeInterval(Double(hour * 3600 + minutes * 60))
                return ["id": UUID().uuidString, "projectID": project, "start": date.timeIntervalSinceReferenceDate,
                        "stop": date.addingTimeInterval(duration).timeIntervalSinceReferenceDate, "note": note]
            }
            var sessions = [
                session(studio, day: -2, hour: 9, minutes: 0, duration: 2160, note: "Project kickoff"),
                session(studio, day: -2, hour: 10, minutes: 0, duration: 4200, note: "Content structure"),
                session(studio, day: -1, hour: 10, minutes: 0, duration: 2400, note: "Design review"),
                session(studio, day: -1, hour: 14, minutes: 10, duration: 5520, note: "Homepage wireframes"),
                session(admin, day: 0, hour: 7, minutes: 30, duration: 1800, note: "Email & invoices"),
                session(brand, day: 0, hour: 8, minutes: 10, duration: 3000, note: "Moodboard"),
                session(admin, day: 0, hour: 9, minutes: 1, duration: 2640, note: "Weekly planning"),
                session(brand, day: 0, hour: 10, minutes: 0, duration: 4800, note: "Visual direction"),
                session(studio, day: 0, hour: 11, minutes: 30, duration: 6804, note: "Responsive layouts")
            ]
            sessions.append(["id": UUID().uuidString, "projectID": studio, "start": Date().addingTimeInterval(-5076).timeIntervalSinceReferenceDate, "note": "Homepage explorations"])
            let ledger: [String: Any] = [
                "version": 1,
                "projects": [["id": studio, "name": "Studio website", "colorHex": "007AFF"],
                             ["id": brand, "name": "Brand exploration", "colorHex": "AF52DE"],
                             ["id": admin, "name": "Admin & planning", "colorHex": "FF9500"]],
                "sessions": sessions
            ]
            try JSONSerialization.data(withJSONObject: ledger).write(to: file)
        }
        let app = XCUIApplication()
        app.launchEnvironment["TIMELY_TEST_LEDGER_PATH"] = file.path
        app.launchEnvironment["TIMELY_TEST_WINDOW_WIDTH"] = String(width)
        app.launchEnvironment["TIMELY_TEST_WINDOW_HEIGHT"] = String(height)
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows["Timely"].waitForExistence(timeout: 10))
        return (app, file)
    }

    @MainActor
    private func capture(_ element: XCUIElement, _ name: String) throws {
        let screenshot = element.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("timely-\(name).png")
        try screenshot.pngRepresentation.write(to: url)
        print("SCREENSHOT: \(url.path)")
    }

    @MainActor
    func testDesktopDesignAndNavigation() throws {
        let (app, file) = try launch()
        defer { app.terminate(); try? FileManager.default.removeItem(at: file) }
        let window = app.windows["Timely"]
        XCTAssertTrue(window.buttons["Stop Timer"].exists)
        XCTAssertTrue(window.buttons["Edit description"].exists)
        XCTAssertGreaterThan(window.buttons["Stop Timer"].frame.midX, window.buttons["Choose project"].frame.maxX)
        XCTAssertFalse(window.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", "including active")).firstMatch.exists)
        try capture(window, "overview")
        window.buttons["By day"].click()
        XCTAssertTrue(window.buttons["Previous week"].waitForExistence(timeout: 5))
        XCTAssertEqual(window.buttons.matching(identifier: "Edit session").count, 6)
        try capture(window, "by-day")
        window.buttons["Previous week"].click()
        XCTAssertTrue(window.buttons["Back to this week"].exists)
        window.buttons["Back to this week"].click()
        window.buttons["By project"].click()
        XCTAssertGreaterThan(window.buttons.matching(identifier: "Edit session").count, 1)
        try capture(window, "by-project")
        window.buttons["Search"].click()
        let search = window.textFields["Search sessions and projects"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.click()
        search.typeText("Responsive")
        XCTAssertEqual(window.buttons.matching(identifier: "Edit session").count, 1)
        window.buttons["Close search"].click()
    }

    @MainActor
    func testCompactNavigationAndEditor() throws {
        let (app, file) = try launch(width: 480, height: 760)
        defer { app.terminate(); try? FileManager.default.removeItem(at: file) }
        let window = app.windows["Timely"]
        XCTAssertTrue(window.buttons[XCUIIdentifierCloseWindow].isHittable)
        XCTAssertTrue(window.buttons[XCUIIdentifierMinimizeWindow].isHittable)
        try capture(window, "compact-overview")
        window.buttons["Show sidebar"].click()
        app.buttons["By day"].click()
        XCTAssertTrue(window.buttons["Previous week"].waitForExistence(timeout: 5))
        try capture(window, "compact-day")
        window.buttons.matching(identifier: "Edit session").element(boundBy: 1).click()
        XCTAssertTrue(app.staticTexts["Edit Session"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["Session description"].exists)
        app.buttons["Cancel"].click()
    }

    @MainActor
    func testStartStopAndPersistence() throws {
        let (app, file) = try launch(populated: false)
        defer { app.terminate(); try? FileManager.default.removeItem(at: file) }
        let window = app.windows["Timely"]
        window.buttons["Start Timer"].click()
        let search = app.searchFields["Find or create a project"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(window.frame.contains(search.frame))
        try capture(window, "project-picker")
        search.typeText("UI Test Project\n")
        XCTAssertTrue(window.buttons["Stop Timer"].waitForExistence(timeout: 5))
        window.buttons["Edit description"].click()
        let description = window.textFields["Session description"]
        description.click()
        description.typeText("A saved session\n")
        window.buttons["Stop Timer"].click()
        XCTAssertTrue(window.buttons["Start Timer"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.activate()
        XCTAssertTrue(window.buttons["Start Timer"].waitForExistence(timeout: 10))
        window.buttons["By day"].click()
        XCTAssertEqual(window.buttons.matching(identifier: "Edit session").count, 1)
    }

    @MainActor
    func testProjectCreationAndMenuBarDashboard() throws {
        let (app, file) = try launch()
        defer { app.terminate(); try? FileManager.default.removeItem(at: file) }
        let window = app.windows["Timely"]
        window.buttons["New project"].firstMatch.click()
        let name = app.textFields["Project name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("New design project")
        app.buttons["Create Project"].click()
        XCTAssertTrue(window.buttons["Stop Timer"].waitForExistence(timeout: 5))
        XCTAssertTrue(window.buttons["New design project"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.sheets.firstMatch)
        waitForExpectations(timeout: 5)
        app.menuBars.menuBarItems["Timer"].click()
        app.menuItems["Show Timer Menu"].click()
        try capture(app, "menu-active-screen")
        XCTAssertTrue(app.buttons["Open dashboard"].waitForExistence(timeout: 5))
        let popover = app.descendants(matching: .dialog).matching(identifier: "Timer menu").firstMatch
        if popover.exists { try capture(popover, "menu-active") }
        popover.buttons["Stop Timer"].click()
        XCTAssertTrue(app.staticTexts["No timer running"].waitForExistence(timeout: 5))
        if popover.exists { try capture(popover, "menu-idle") }
        app.buttons["Open dashboard"].click()
        XCTAssertTrue(window.buttons["Start Timer"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFloatingTimerControlsAndVisibilityPersistence() throws {
        let (app, file) = try launch()
        defer { app.terminate(); try? FileManager.default.removeItem(at: file) }
        let panel = app.descendants(matching: .any).matching(identifier: "Floating Timer").firstMatch
        if !panel.exists {
            app.menuBars.menuBarItems["View"].click()
            app.menuItems["Show Floating Timer"].click()
        }
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        app.windows["Timely"].buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertFalse(app.windows["Timely"].exists)
        panel.buttons["Open Timely Window"].click()
        XCTAssertTrue(app.windows["Timely"].waitForExistence(timeout: 5))
        panel.buttons["Stop Timer"].hover()
        try capture(panel, "floating-hover")
        app.windows["Timely"].buttons["Search"].hover()
        try capture(panel, "floating-rest")
        panel.buttons["Stop Timer"].click()
        XCTAssertTrue(panel.buttons["Start Timer"].waitForExistence(timeout: 5))
        panel.buttons["Start Timer"].click()
        XCTAssertTrue(panel.buttons["Stop Timer"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        app.activate()
        app.menuBars.menuBarItems["View"].click()
        app.menuItems["Hide Floating Timer"].click()
        XCTAssertFalse(panel.exists)
    }
}

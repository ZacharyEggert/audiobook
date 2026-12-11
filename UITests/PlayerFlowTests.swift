import XCTest

/// Flows on the seeded demo library (`-UITestSeedLibrary`, a fake engine), plus an accessibility audit of each
/// screen (PLAN §7, roadmap 8.1).
@MainActor final class PlayerFlowTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestSeedLibrary"]
        app.launch()
    }

    private func button(labelStartingWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func openPlayer() {
        let mini = button(labelStartingWith: "Now playing")
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        mini.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
    }

    func testOpensBookFromLibrary() {
        launch()
        app.tabBars.buttons["Library"].tap()
        button(labelStartingWith: "Moby-Dick").tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
    }

    func testPlayPause() {
        launch()
        openPlayer()
        let button = app.buttons["player.playPause"]
        XCTAssertEqual(button.label, "Play")
        button.tap()
        XCTAssertEqual(button.label, "Pause")
        button.tap()
        XCTAssertEqual(button.label, "Play")
    }

    func testJumpsToChapter() {
        launch()
        openPlayer()
        app.buttons["Chapters"].tap()
        let sermon = button(labelStartingWith: "9, The Sermon")
        XCTAssertTrue(sermon.waitForExistence(timeout: 5))
        sermon.tap()
        XCTAssertTrue(app.staticTexts["The Sermon"].waitForExistence(timeout: 5))
    }

    func testAddsBookmark() {
        launch()
        openPlayer()
        app.buttons["Bookmark"].tap()
        app.buttons["Add Bookmark"].tap()
        app.buttons["Bookmark"].tap()
        app.buttons["Show Bookmarks"].tap()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertEqual(list.buttons.count, 3) // two seeded, one added
    }

    func testStartsSleepTimer() {
        launch()
        openPlayer()
        let sleep = app.buttons["Sleep Timer"]
        XCTAssertEqual(sleep.value as? String, "Off")
        sleep.tap()
        app.buttons["15 minutes"].tap()
        XCTAssertNotEqual(sleep.value as? String, "Off")
    }

    func testChangesSpeed() {
        launch()
        openPlayer()
        app.buttons["Speed"].tap()
        app.buttons["1.5×"].tap()
        app.buttons["Done"].tap()
        XCTAssertEqual(app.buttons["Speed"].value as? String, "1.5 times")
    }

    func testAccessibilityAudit() throws {
        launch()
        for tab in ["Home", "Library", "Stats", "Settings"] {
            app.tabBars.buttons[tab].tap()
            try audit(tab)
        }
        app.tabBars.buttons["Library"].tap()
        button(labelStartingWith: "Moby-Dick").tap()
        try audit("Book detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        openPlayer()
        try audit("Player")
        for (sheet, close) in [("Chapters", "Done"), ("Speed", "Done")] {
            app.buttons[sheet].tap()
            XCTAssertTrue(app.buttons[close].waitForExistence(timeout: 5))
            try audit(sheet)
            app.buttons[close].tap()
        }
        app.buttons["Sleep Timer"].tap()
        try audit("Sleep timer")
        XCTAssertTrue(issues.isEmpty, issues.joined(separator: "\n"))
    }

    /// Collects every issue, so one run lists them all; `testAccessibilityAudit` fails at the end if there were any.
    private var issues: [String] = []

    private func audit(_ screen: String) throws {
        // Contrast, clipping and Dynamic Type are left to ContrastTests and the AX3 snapshots: here the audit misreads
        // text under floating glass and sheets mid-transition, and flags cover art and system controls.
        let types = XCUIAccessibilityAuditType.all.subtracting([.contrast, .textClipped, .dynamicType])
        try app.performAccessibilityAudit(for: types) { issue in
            // No element: system chrome or content behind a modal sheet, neither ours to fix
            guard issue.element != nil else { return true }
            let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "?"
            self.issues.append("\(screen): \(issue.compactDescription): \(element)")
            return true
        }
    }
}

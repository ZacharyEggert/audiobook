import XCTest

/// App Store screenshots of the demo library, for `fastlane screenshots` (fastlane/Snapfile). Each `shot` lands where
/// fastlane snapshot collects from; outside fastlane they're only attached to the test result.
@MainActor final class ScreenshotTests: XCTestCase {
    func testAppStoreScreenshots() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSeedLibrary"]
        app.launch()

        shot("01-Home")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now playing'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Chapters"].waitForExistence(timeout: 5))
        shot("02-Player")
        app.buttons["Chapters"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        shot("03-Chapters")
        app.buttons["Done"].tap()
        app.buttons["Sleep Timer"].tap()
        XCTAssertTrue(app.buttons["15 minutes"].waitForExistence(timeout: 5))
        shot("04-SleepTimer")
        app.buttons["Done"].tap()
        app.buttons["Close"].tap()
        // Taps on the tab bar are dropped while the player is still dismissing
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Library"].tap()
        let mobyDick = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Moby-Dick'")).firstMatch
        XCTAssertTrue(mobyDick.waitForExistence(timeout: 5))
        shot("05-Library")
        mobyDick.tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 5))
        shot("06-BookDetail")

        app.tabBars.buttons["Stats"].tap()
        shot("07-Stats")
    }

    /// Saves to `~/Library/Caches/tools.fastlane/screenshots/<device>-<name>.png` on the host, as fastlane's
    /// SnapshotHelper does. ponytail: no language switching; add SnapshotHelper's locale handling with a second language
    private func shot(_ name: String) {
        sleep(1) // ponytail: fixed settle for transitions and glass; wait on an element if shots come out mid-animation
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        let env = ProcessInfo.processInfo.environment
        guard let home = env["SIMULATOR_HOST_HOME"], let device = env["SIMULATOR_DEVICE_NAME"] else { return }
        let folder = URL(filePath: home).appending(path: "Library/Caches/tools.fastlane/screenshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let clean = device.replacing(#/^Clone \d+ of /#, with: "")
        try? screenshot.pngRepresentation.write(to: folder.appending(path: "\(clean)-\(name).png"))
    }
}

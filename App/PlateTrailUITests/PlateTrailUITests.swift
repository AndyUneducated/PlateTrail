import XCTest

/// Drives the app with a made-up road video in place of the camera.
/// Generate it first: `swift run plate-bench demo-video --out /tmp/platetrail-demo.mov`.
@MainActor
final class PlateTrailUITests: XCTestCase {
    static let video = ProcessInfo.processInfo.environment["PLATETRAIL_TEST_VIDEO"] ?? "/tmp/platetrail-demo.mov"

    private func launch(video: Bool = true, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // Arguments of the form "-key value" override stored settings, so every test starts from the same look.
        app.launchArguments = ["-inMemoryStore", "-noLocation", "-videoEveryFrame", "-palette", "amber", "-appearance", "system"] + extra
        if video { app.launchEnvironment["PLATETRAIL_VIDEO"] = Self.video }
        app.launch()
        return app
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testATripRecordsPlatesThenShowsThemAndCanBeDeleted() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.video), "demo video missing at \(Self.video)")
        let app = launch()
        attach(app, "home-empty")
        XCTAssertTrue(app.staticTexts["Your trips will appear here."].waitForExistence(timeout: 10))

        app.buttons["startTrip"].tap()
        let count = app.staticTexts["plateCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        // The clip shows two plates, two road signs and lettering on a truck. Exactly the two plates must be recorded.
        let two = NSPredicate(format: "label == '2'")
        wait(for: [expectation(for: two, evaluatedWith: count)], timeout: 180)
        attach(app, "live-two-plates")
        XCTAssertTrue(app.staticTexts["7ABC123"].exists)
        XCTAssertTrue(app.staticTexts["KLM4821"].exists)

        // The clip ends and the trip ends with it; ending by hand is also fine.
        if app.buttons["endTrip"].exists { app.buttons["endTrip"].tap() }
        XCTAssertTrue(count.waitForNonExistence(timeout: 10), "the live screen did not close after ending the trip")
        XCTAssertTrue(app.buttons["startTrip"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Your trips will appear here."].exists)
        attach(app, "home-one-trip")

        let trip = app.descendants(matching: .any).matching(identifier: "tripRow").firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 5))
        trip.tap()
        XCTAssertTrue(app.staticTexts["7ABC123"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["KLM4821"].exists)
        XCTAssertFalse(app.staticTexts["EXIT25"].exists)
        attach(app, "trip-detail")

        app.staticTexts["7ABC123"].tap()
        XCTAssertTrue(app.staticTexts["First seen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Confidence"].exists)
        attach(app, "plate-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["deleteTrip"].tap()
        // The confirmation's button, not the toolbar button that opened it.
        let confirm = app.buttons.matching(NSPredicate(format: "label == 'Delete trip' AND identifier != 'deleteTrip'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Your trips will appear here."].waitForExistence(timeout: 5))
    }

    func testEveryPaletteCanBeChosenInBothAppearances() {
        let app = launch(video: false)
        app.buttons["settings"].tap()
        for palette in ["amber", "signal", "plate", "ember", "graphite"] {
            let button = app.buttons["palette-\(palette)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            XCTAssertTrue(button.isSelected)
            attach(app, "settings-\(palette)")
        }
        XCUIDevice.shared.appearance = .dark
        attach(app, "settings-graphite-dark")
        XCUIDevice.shared.appearance = .light
    }

    func testTappingASoundSelectsItAndTappingAgainKeepsIt() {
        let app = launch(video: false)
        app.buttons["settings"].tap()
        for sound in ["chime", "radar", "shutter", "tick", "off"] {
            let button = app.buttons["sound-\(sound)"]
            if !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            XCTAssertTrue(button.isSelected)
            button.tap()
            XCTAssertTrue(button.isSelected, "tapping the chosen sound again replays it and leaves it chosen")
        }
    }

    func testWithoutACameraStartingATripExplainsWhy() {
        let app = launch(video: false)
        app.buttons["startTrip"].tap()
        // The simulator has no camera.
        XCTAssertTrue(app.alerts["Recognition stopped"].waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["startTrip"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Your trips will appear here."].exists || app.cells.count >= 1)
    }

    func testLandscapeShowsTheSameControls() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.video), "demo video missing at \(Self.video)")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        app.buttons["startTrip"].tap()
        XCTAssertTrue(app.staticTexts["plateCount"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["endTrip"].isHittable)
        let one = NSPredicate(format: "label != '0'")
        wait(for: [expectation(for: one, evaluatedWith: app.staticTexts["plateCount"])], timeout: 120)
        attach(app, "live-landscape")
        // In landscape the picture is wider than tall and the panel sits at the side.
        let frame = app.windows.firstMatch.frame
        XCTAssertGreaterThan(frame.width, frame.height, "the interface did not rotate")
        app.buttons["endTrip"].tap()
        XCTAssertTrue(app.staticTexts["plateCount"].waitForNonExistence(timeout: 10), "the live screen did not close after ending the trip")
        XCTAssertTrue(app.buttons["startTrip"].waitForExistence(timeout: 10))
    }
}

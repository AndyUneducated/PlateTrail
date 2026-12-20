import XCTest

/// Drives the app with a made-up road video in place of the camera.
/// Generate it first: `swift run plate-bench demo-video --out /tmp/platetrail-demo.mov`.
@MainActor
final class PlateTrailUITests: XCTestCase {
    static let video = ProcessInfo.processInfo.environment["PLATETRAIL_TEST_VIDEO"] ?? "/tmp/platetrail-demo.mov"

    /// A shorter clip of the same scene, for tests in which nothing is confirmed live and every frame is read in full.
    static let shortVideo = "/tmp/platetrail-demo-short.mov"

    private func launch(video: Bool = true, short: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // Arguments of the form "-key value" override stored settings, so every test starts from the same look.
        app.launchArguments = ["-inMemoryStore", "-noLocation", "-videoEveryFrame", "-palette", "amber", "-appearance", "system"]
            + (extra.contains("-mode") ? [] : ["-mode", "steady"]) + extra
        if video { app.launchEnvironment["PLATETRAIL_VIDEO"] = short ? Self.shortVideo : Self.video }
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
        // Debug logs are on unless switched off, so the trip has one to export.
        XCTAssertTrue(app.buttons["exportLog"].exists, "the trip kept no debug log")
        attach(app, "trip-detail")

        app.staticTexts["7ABC123"].tap()
        XCTAssertTrue(app.staticTexts["First seen"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Confidence"].exists)
        attach(app, "plate-detail")

        // A reading can be wrong: the number can be corrected by hand, and nonsense is refused.
        app.buttons["editNumber"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(XCUIKeyboardKey.delete.rawValue + "8")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["7ABC128"].waitForExistence(timeout: 5), "the corrected number is not in the trip")
        XCTAssertFalse(app.staticTexts["7ABC123"].exists)
        app.staticTexts["7ABC128"].tap()
        // The row reads "Number: Entered by you"; the second part is exposed as the row's value.
        let byHand = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Entered by you' OR value CONTAINS 'Entered by you'")).firstMatch
        XCTAssertTrue(byHand.waitForExistence(timeout: 5), "a corrected number is not marked as entered by hand")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Back on the first screen: searching finds the plate across trips, and the states map opens.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["states"].tap()
        XCTAssertTrue(app.staticTexts["statesCount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["state-CA"].exists && app.buttons["state-ME"].exists)
        attach(app, "states")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("klm")
        let result = app.descendants(matching: .any).matching(identifier: "searchResult").firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "searching for part of a number found nothing")
        XCTAssertTrue(app.staticTexts["KLM4821"].exists)
        attach(app, "search")
        search.typeText("zzz")
        XCTAssertTrue(result.waitForNonExistence(timeout: 5))
        // Leave the search: the button that does so is named differently across system versions, so fall back to emptying the field.
        let leave = app.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Close', 'Clear text'}")).firstMatch
        if leave.exists { leave.tap() } else { search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6)) }
        if app.keyboards.count > 0, app.keyboards.buttons["Search"].exists { app.keyboards.buttons["Search"].tap() }
        let again = app.descendants(matching: .any).matching(identifier: "tripRow").firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        again.tap()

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
        openSettingsPage(app, "settings-display")
        for palette in ["amber", "signal", "plate", "ember", "graphite"] {
            let button = app.buttons["palette-\(palette)"]
            for _ in 0..<6 where !(button.exists && button.isHittable) { app.swipeUp() }
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            XCTAssertTrue(button.isSelected)
            attach(app, "settings-\(palette)")
        }
        XCUIDevice.shared.appearance = .dark
        attach(app, "settings-graphite-dark")
        XCUIDevice.shared.appearance = .light
    }

    func testEachRecordingModeCanBeChosenAndExplainsItself() {
        let app = launch(video: false)
        app.buttons["settings"].tap()
        for mode in ["confirmedOnly", "most", "steady"] {
            let row = app.buttons["mode-\(mode)"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
            XCTAssertTrue(row.isSelected)
            app.buttons["info-\(mode)"].tap()
            XCTAssertTrue(app.staticTexts["What happens"].waitForExistence(timeout: 5))
            attach(app, "mode-info-\(mode)")
            app.buttons["Done"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
        }
        // The camera choice: three round buttons, one of them chosen, with what it trades shown underneath.
        for lens in ["wide", "telephoto", "wide2x"] {
            let button = app.buttons["lens-\(lens)"]
            for _ in 0..<3 where !(button.exists && button.isHittable) { app.swipeUp() }
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            XCTAssertTrue(button.isSelected)
        }
        XCTAssertTrue(app.staticTexts["Reading distance"].exists)
        attach(app, "settings-lens")
        for _ in 0..<3 where !app.buttons["mode-steady"].isHittable { app.swipeDown() }
        attach(app, "settings-top")
        // Recording mode is the first thing in Settings: it is on screen without scrolling, colours are not.
        XCTAssertTrue(app.buttons["mode-steady"].isHittable)
        XCTAssertFalse(app.buttons["palette-graphite"].exists && app.buttons["palette-graphite"].isHittable)
    }

    func testAPlateThatCannotBeConfirmedLiveIsKeptAsAPictureAndThenRead() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.shortVideo), "short demo video missing at \(Self.shortVideo): plate-bench demo-video --out \(Self.shortVideo) --seconds 5")
        // "As many as possible": since 0.9.0 Steady needs two agreeing pictures, and in this short clip the second plate
        // passes so close that one of the first plate's two pictures shows both. Steady keeps it as a picture to read.
        let app = launch(short: true, extra: ["-neverConfirmLive", "-mode", "most"])
        app.buttons["startTrip"].tap()
        let count = app.staticTexts["plateCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        // Nothing can be confirmed from the live picture, so plates arrive as pictures first.
        XCTAssertTrue(app.staticTexts["pictureCount"].waitForExistence(timeout: 120), "no plate was kept as a picture")
        attach(app, "live-pictures")
        // The clip ends, the trip ends, and the pictures are read afterwards.
        XCTAssertTrue(count.waitForNonExistence(timeout: 420))
        let trip = app.descendants(matching: .any).matching(identifier: "tripRow").firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        sleep(8)
        trip.tap()
        XCTAssertTrue(app.staticTexts["7ABC123"].waitForExistence(timeout: 30), "the picture of the first plate never became its number")
        XCTAssertFalse(app.staticTexts["EXIT25"].exists)
        attach(app, "trip-after-pictures-read")
    }

    func testInConfirmedOnlyModeNothingIsKeptAsAPicture() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.shortVideo), "short demo video missing at \(Self.shortVideo): plate-bench demo-video --out \(Self.shortVideo) --seconds 5")
        let app = launch(short: true, extra: ["-neverConfirmLive", "-mode", "confirmedOnly"])
        app.buttons["startTrip"].tap()
        let count = app.staticTexts["plateCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        XCTAssertTrue(count.waitForNonExistence(timeout: 420))
        XCTAssertFalse(app.staticTexts["7ABC123"].exists)
        // An empty trip is still listed, with nothing to read.
        let trip = app.descendants(matching: .any).matching(identifier: "tripRow").firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 10))
        trip.tap()
        XCTAssertTrue(app.staticTexts["No locations"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Not read yet"].exists)
    }

    /// The rows under "More" on the first page of Settings lead one level in.
    private func openSettingsPage(_ app: XCUIApplication, _ identifier: String) {
        let row = app.buttons[identifier]
        for _ in 0..<4 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(identifier) row in Settings")
        row.tap()
    }

    func testAboutShowsTheVersionAndKeepsTheDebugLogSwitch() {
        let app = launch(video: false)
        app.buttons["settings"].tap()
        // The first page holds what changes between drives and three rows; nothing else.
        XCTAssertTrue(app.buttons["mode-steady"].isHittable)
        XCTAssertFalse(app.switches["saveDebugLogs"].exists)
        openSettingsPage(app, "settings-about")
        // The test bundle carries the same version as the app, so this does not need changing at every release.
        let version = Bundle(for: Self.self).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", version, version)).firstMatch.waitForExistence(timeout: 5), "the version \(version) is not shown")
        let logs = app.switches["saveDebugLogs"]
        XCTAssertTrue(logs.waitForExistence(timeout: 5))
        XCTAssertEqual(logs.value as? String, "1", "debug logs are kept unless switched off")
        attach(app, "settings-about")
    }

    func testTappingASoundSelectsItAndTappingAgainKeepsIt() {
        let app = launch(video: false)
        app.buttons["settings"].tap()
        openSettingsPage(app, "settings-alerts")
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

    /// Not a test: plays the drive at dusk through the app for the README's recording and pictures.
    /// Skipped unless `Scripts/make-readme-media.sh` runs it.
    /// Xcode keeps a test's screen recording only when the test fails, so it ends by failing on purpose; see
    /// `Scripts/make-readme-media.sh`.
    func testShowcaseForTheReadme() throws {
        let clip = "/tmp/platetrail-showcase.mov"
        let recording = ProcessInfo.processInfo.environment["PLATETRAIL_KEEP_RECORDING"] != nil
        try XCTSkipUnless(recording && FileManager.default.fileExists(atPath: clip), "only run by Scripts/make-readme-media.sh")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        // Every frame is read, which in the simulator is slower than the clip plays: the recording is sped up afterwards.
        app.launchArguments = ["-inMemoryStore", "-noLocation", "-videoEveryFrame", "-palette", "amber", "-appearance", "dark", "-mode", "steady", "-showPerformance", "<false/>"]
        app.launchEnvironment["PLATETRAIL_VIDEO"] = clip
        app.launch()
        app.buttons["startTrip"].tap()
        let count = app.staticTexts["plateCount"]
        XCTAssertTrue(count.waitForExistence(timeout: 15))
        // The count can step over a number between two looks, so it is compared, not matched.
        for (index, wanted) in [6, 14].enumerated() {
            let reached = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (Int(count.label) ?? 0) >= wanted }, object: nil)
            wait(for: [reached], timeout: 300)
            attach(app, "showcase-live-\(index)")
        }
        // The clip ends and the trip with it.
        XCTAssertTrue(count.waitForNonExistence(timeout: 400), "the clip did not end")
        XCUIDevice.shared.orientation = .portrait
        let trip = app.descendants(matching: .any).matching(identifier: "tripRow").firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 15))
        attach(app, "showcase-home")
        trip.tap()
        XCTAssertTrue(app.staticTexts["7ABC123"].waitForExistence(timeout: 5))
        attach(app, "showcase-trip")
        app.staticTexts["7ABC123"].tap()
        XCTAssertTrue(app.staticTexts["First seen"].waitForExistence(timeout: 5))
        attach(app, "showcase-plate")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["states"].tap()
        XCTAssertTrue(app.staticTexts["statesCount"].waitForExistence(timeout: 5))
        attach(app, "showcase-states")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["settings"].tap()
        attach(app, "showcase-settings")
        XCTFail("failing on purpose so that the screen recording is kept")
    }
}

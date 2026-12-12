import XCTest

/// "Pofuduk'un Gökyüzü Dünyası" from the tap on Pofuduk to the way back home, in the flat world (no GPU needed on the
/// CI runner; the 3D world is checked by hand on a device). Pictures of every step go to the CI artifact.
final class SkyWorldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", "sunny", "-pofuduk.soundOn", "NO", "-pofuduk.fixedHour", "15",
                               "-pofuduk.skyFlat", "YES", "-pofuduk.skySeed", "7"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Örnek veri — gerçek tahmin değil"].waitForExistence(timeout: 15))
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else { return }
        let file = URL(fileURLWithPath: "\(artifacts)/sky-\(name).png")
        try? app.screenshot().pngRepresentation.write(to: file)
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let found = element.waitForExistence(timeout: timeout)
        if !found { shoot(app, "failed") }
        XCTAssertTrue(found, "\(element) is missing", file: file, line: line)
        // The invitation now has three buttons: on a small screen the last may sit below the fold.
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        element.tap()
    }

    private func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testInvitationNotNowThenTheWorldTheIslandsTheStormGameAndBackHome() {
        let app = launch()
        let pofuduk = element("pofuduk-character", in: app)

        // "Şimdi değil": the home screen goes on.
        tap(pofuduk, in: app)
        XCTAssertTrue(text("Gökyüzü Dünyası'nı keşfetmek", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Hızlı oyun: Hava Macerası"].exists, "the arcade game stays one tap away")
        shoot(app, "invitation")
        tap(app.buttons["Şimdi değil"], in: app)
        // Without sound the bubble shows the last sentence of the answer.
        XCTAssertTrue(text("Gökyüzü Dünyası seni bekleyecek", in: app).waitForExistence(timeout: 8)
                      || text("Ne zaman istersen buradayım", in: app).exists)
        XCTAssertTrue(app.textFields["Soru"].exists)
        app.swipeDown()

        // "Hadi keşfedelim!": the world opens.
        tap(pofuduk, in: app)
        tap(app.buttons["Hadi keşfedelim!"], in: app)
        XCTAssertTrue(element("sky-world", in: app).waitForExistence(timeout: 15))
        XCTAssertTrue(element("island-storm", in: app).waitForExistence(timeout: 10), "the island list is always there")
        shoot(app, "square")

        // An island: card, back, and again.
        tap(element("island-storm", in: app), in: app)
        XCTAssertTrue(element("island-card", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(text("Fırtına Vadisi", in: app).exists)
        shoot(app, "island")
        tap(element("island-back", in: app), in: app)
        XCTAssertTrue(element("island-storm", in: app).waitForExistence(timeout: 8))
        tap(element("island-sun", in: app), in: app)
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(text("çok yakında", in: app).waitForExistence(timeout: 5), "an island without its game yet says so")
        tap(element("island-back", in: app), in: app)

        // Fırtına Vadisi: rules, countdown, playing, pause, quit.
        tap(element("island-storm", in: app), in: app)
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(element("storm-start", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(text("kurgusaldır", in: app).exists, "the lightning is said to be fiction")
        shoot(app, "storm-rules")
        tap(element("storm-start", in: app), in: app)
        XCTAssertTrue(element("storm-countdown", in: app).waitForExistence(timeout: 5))
        shoot(app, "storm-countdown")
        Thread.sleep(forTimeInterval: 4)
        element("storm-left", in: app).tap()
        element("storm-right", in: app).tap()
        shoot(app, "storm-playing")
        tap(element("storm-pause", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Biraz dinlenelim mi?"].waitForExistence(timeout: 5))
        shoot(app, "storm-paused")
        tap(element("storm-resume", in: app), in: app)
        tap(element("storm-pause", in: app), in: app)
        tap(element("storm-quit", in: app), in: app)
        XCTAssertTrue(element("island-card", in: app).waitForExistence(timeout: 8))

        // Settings and the wardrobe open and close.
        tap(element("island-back", in: app), in: app)
        tap(element("sky-settings", in: app), in: app)
        XCTAssertTrue(element("sky-difficulty", in: app).waitForExistence(timeout: 5))
        shoot(app, "settings")
        tap(element("sky-sheet-done", in: app), in: app)
        tap(element("sky-characters", in: app), in: app)
        XCTAssertTrue(text("Henüz açılmış aksesuar yok", in: app).waitForExistence(timeout: 5))
        tap(element("sky-sheet-done", in: app), in: app)

        // Home again, as it was.
        tap(element("sky-exit", in: app), in: app)
        XCTAssertTrue(app.textFields["Soru"].waitForExistence(timeout: 8))
        XCTAssertTrue(element("pofuduk-character", in: app).exists)
        shoot(app, "home-again")
    }
}

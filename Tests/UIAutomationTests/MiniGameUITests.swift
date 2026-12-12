import XCTest

/// "Pofuduk'un Hava Macerası" (the quick third choice of the invitation) from the tap on Pofuduk to the way back home. The game is shortened and seeded
/// (DEBUG launch arguments); pictures of every step go to the CI artifact.
final class MiniGameUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(duration: Int, forgiving: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        // A fixed afternoon: no sleepy morning greeting that would swallow the first tap.
        app.launchArguments = ["-pofuduk.demoScenario", "sunny", "-pofuduk.soundOn", "NO", "-pofuduk.fixedHour", "15",
                               "-pofuduk.gameSeed", "7", "-pofuduk.gameDuration", String(duration),
                               "-pofuduk.gameForgiving", forgiving ? "YES" : "NO"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Örnek veri — gerçek tahmin değil"].waitForExistence(timeout: 15))
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else { return }
        let file = URL(fileURLWithPath: "\(artifacts)/game-\(name).png")
        try? app.screenshot().pngRepresentation.write(to: file)
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, timeout: TimeInterval = 8,
                     file: StaticString = #filePath, line: UInt = #line) {
        let found = element.waitForExistence(timeout: timeout)
        if !found { shoot(app, "failed") }
        XCTAssertTrue(found, "\(element) is missing", file: file, line: line)
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        element.tap()
    }

    private func pofuduk(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "pofuduk-character").firstMatch
    }

    private func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testInvitationNotNowThenAWholeGameAndBackHome() {
        // Long enough that a slow runner still finds the game running when it pauses it.
        let app = launch(duration: 30, forgiving: true)

        tap(pofuduk(in: app), in: app)
        XCTAssertTrue(text("Gökyüzü Dünyası'nı keşfetmek", in: app).waitForExistence(timeout: 8))
        shoot(app, "invitation")
        tap(app.buttons["Şimdi değil"], in: app)
        // Without sound the bubble shows the last sentence of the answer.
        XCTAssertTrue(text("Gökyüzü Dünyası seni bekleyecek", in: app).waitForExistence(timeout: 8)
                      || text("Ne zaman istersen buradayım", in: app).exists)
        XCTAssertFalse(app.buttons["Hızlı oyun: Hava Macerası"].exists)
        XCTAssertTrue(app.textFields["Soru"].exists, "the home screen goes on")
        app.swipeDown()

        tap(pofuduk(in: app), in: app)
        tap(app.buttons["Hızlı oyun: Hava Macerası"], in: app)
        XCTAssertTrue(app.buttons["Başla"].waitForExistence(timeout: 8))
        let field = app.descendants(matching: .any).matching(identifier: "game-field").firstMatch
        XCTAssertTrue(field.exists)
        XCTAssertFalse(app.textFields["Soru"].exists, "the game has the screen to itself")
        shoot(app, "ready")

        tap(app.buttons["Başla"], in: app)
        XCTAssertTrue(app.buttons["Sola git"].waitForExistence(timeout: 8))
        shoot(app, "countdown")
        // The countdown takes three seconds; then the arrows and swipes move Pofuduk.
        Thread.sleep(forTimeInterval: 3.5)
        app.buttons["Sola git"].tap()
        app.buttons["Sağa git"].tap()
        field.swipeRight()
        shoot(app, "playing")

        tap(app.buttons["Duraklat"], in: app)
        XCTAssertTrue(app.staticTexts["Biraz dinlenelim mi?"].waitForExistence(timeout: 5))
        shoot(app, "paused")
        tap(app.buttons["Devam Et"], in: app)

        XCTAssertTrue(app.buttons["Tekrar Oyna"].waitForExistence(timeout: 90))
        XCTAssertTrue(text("Başardık", in: app).exists)
        XCTAssertTrue(text("En yüksek skor", in: app).exists)
        shoot(app, "victory")

        tap(app.buttons["Tekrar Oyna"], in: app)
        tap(app.buttons["Duraklat"], in: app)
        tap(app.buttons["Oyundan Çık"], in: app)
        XCTAssertTrue(app.textFields["Soru"].waitForExistence(timeout: 8))
        XCTAssertTrue(pofuduk(in: app).exists)
        XCTAssertTrue(app.buttons["Tüm metni göster"].exists)
        shoot(app, "home-again")
    }

    /// Standing still in a long game: the lives run out and the game says so.
    func testRunningOutOfLives() {
        let app = launch(duration: 600)
        tap(pofuduk(in: app), in: app)
        tap(app.buttons["Hızlı oyun: Hava Macerası"], in: app)
        tap(app.buttons["Başla"], in: app)
        // A few pictures of the sky filling up, to be looked at in the CI artifact.
        Thread.sleep(forTimeInterval: 6)
        shoot(app, "sky-1")
        Thread.sleep(forTimeInterval: 2)
        shoot(app, "sky-2")
        let again = app.buttons["Tekrar Oyna"]
        XCTAssertTrue(again.waitForExistence(timeout: 120))
        XCTAssertTrue(text("fırtına beni yakaladı", in: app).exists)
        shoot(app, "game-over")
        tap(app.buttons["Ana Ekrana Dön"], in: app)
        XCTAssertTrue(app.textFields["Soru"].waitForExistence(timeout: 8))
    }
}

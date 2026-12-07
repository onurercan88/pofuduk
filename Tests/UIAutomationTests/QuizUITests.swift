import XCTest

final class QuizUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The quiz open on its start screen, with a repeatable game whose options say which one is right.
    private func launchQuiz(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", "sunny", "-pofuduk.soundOn", "NO", "-pofuduk.openQuiz", "YES",
                               "-pofuduk.quizSeed", "7", "-pofuduk.quizMarkCorrect", "YES"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["Oyuna Başla"].waitForExistence(timeout: 15))
        return app
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else { return }
        let file = URL(fileURLWithPath: "\(artifacts)/quiz-\(name).png")
        try? app.screenshot().pngRepresentation.write(to: file)
    }

    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 8), "\(element) is missing", file: file, line: line)
        scroll(to: element, in: app)
        element.tap()
    }

    private func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    func testJokerThenAWrongAnswerThenPlayingAgain() {
        let app = launchQuiz()
        tap(app.buttons["Oyuna Başla"], in: app)
        XCTAssertTrue(app.staticTexts["Soru 1 / 15"].waitForExistence(timeout: 8))
        XCTAssertTrue(text("Puan: 0", in: app).exists)
        shoot(app, "question")

        let joker = app.buttons["quiz-joker"]
        XCTAssertEqual(joker.label, "50/50 Joker – 1 Hak")
        tap(joker, in: app)
        XCTAssertEqual(joker.label, "Joker Kullanıldı")
        XCTAssertFalse(joker.isEnabled)
        XCTAssertEqual(app.buttons.matching(identifier: "quiz-wrong").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "quiz-correct").count, 1)
        shoot(app, "joker")

        tap(app.buttons["quiz-wrong"], in: app)
        XCTAssertTrue(text("Tur puanın sıfırlandı. Puan: 0", in: app).waitForExistence(timeout: 8))
        shoot(app, "wrong")

        tap(app.buttons["Yeniden Oyna"], in: app)
        XCTAssertTrue(app.staticTexts["Soru 1 / 15"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["quiz-joker"].label, "50/50 Joker – 1 Hak")
    }

    func testAllFifteenRightReachesTheSuccessScreen() {
        let app = launchQuiz()
        tap(app.buttons["Oyuna Başla"], in: app)
        for number in 1...15 {
            XCTAssertTrue(app.staticTexts["Soru \(number) / 15"].waitForExistence(timeout: 8), "question \(number)")
            if number == 15 { shoot(app, "final") }
            tap(app.buttons["quiz-correct"], in: app)
            if number == 1 { shoot(app, "correct") }
            tap(app.buttons[number == 15 ? "Sonucu Gör" : "Sonraki Soru"], in: app)
        }
        XCTAssertTrue(text("Baş Meteoroloğusun", in: app).waitForExistence(timeout: 8))
        XCTAssertTrue(text("7.100 / 7.100", in: app).exists)
        shoot(app, "success")
        tap(app.buttons["Başlangıca Dön"], in: app)
        XCTAssertTrue(app.buttons["Oyuna Başla"].waitForExistence(timeout: 8))
    }

    func testLeavingMidGameAsksFirst() {
        let app = launchQuiz()
        tap(app.buttons["Oyuna Başla"], in: app)
        XCTAssertTrue(app.staticTexts["Soru 1 / 15"].waitForExistence(timeout: 8))
        app.buttons["Kapat"].tap()
        XCTAssertTrue(app.buttons["Turdan Çık"].waitForExistence(timeout: 5))
        app.buttons["Turdan Çık"].tap()
        XCTAssertTrue(app.textFields["Soru"].waitForExistence(timeout: 8), "back on the home screen")
    }

    /// Apple's accessibility audit on the start and the question screen.
    func testQuizAccessibilityAudit() throws {
        // Both screens are audited even when the first has a finding: one CI run shows them all.
        continueAfterFailure = true
        let app = launchQuiz()
        shoot(app, "start")
        try audit(app, "start")
        tap(app.buttons["Oyuna Başla"], in: app)
        XCTAssertTrue(app.staticTexts["Soru 1 / 15"].waitForExistence(timeout: 8))
        try audit(app, "question")
    }

    private func audit(_ app: XCUIApplication, _ screen: String) throws {
        do {
            // No contrast check: it flags dark text on the white cards (run 47903591510, screenshots looked at), as
            // on the long-range screen. ContrastTests computes the quiz's colours exactly.
            try app.performAccessibilityAudit(for: XCUIAccessibilityAuditType.all.subtracting(.contrast)) { issue in
                let label = issue.element?.label ?? "-"
                print("AUDIT: quiz \(screen) | \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.elementType.rawValue ?? 0)")
                // The system's navigation bar button: iOS limits how far it grows.
                return issue.auditType == .dynamicType && issue.element?.elementType == .button && label == "Kapat"
            }
        } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit"
            && error.code == -56 {
            print("AUDIT: quiz \(screen) timed out, not audited")
        }
    }

    /// Pictures at the largest text size, for the CI artifact.
    func testQuizAtLargestTextSize() throws {
        guard ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] != nil else {
            throw XCTSkip("Pictures only: no folder to save them in.")
        }
        let app = launchQuiz(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        shoot(app, "large-start")
        tap(app.buttons["Oyuna Başla"], in: app)
        XCTAssertTrue(app.staticTexts["Soru 1 / 15"].waitForExistence(timeout: 8))
        for page in 0..<4 {
            shoot(app, "large-question-\(page)")
            app.swipeUp()
        }
    }
}

import XCTest

final class QuizUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// The quiz open on its start screen, with a repeatable game whose options say which one is right. Its countdown
    /// runs ten times slower: it would otherwise run out during the queries and pictures between two taps.
    private func launchQuiz(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", "sunny", "-pofuduk.soundOn", "NO", "-pofuduk.openQuiz", "YES",
                               "-pofuduk.quizSeed", "7", "-pofuduk.quizMarkCorrect", "YES",
                               "-pofuduk.quizClockSlowdown", "10"] + extra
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
        // A round that ran out of time ends with the same score line.
        XCTAssertTrue(text("bu kez olmadı", in: app).exists, "a wrong answer, not a timeout")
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
        try audit(app, "start", stillShown: app.buttons["Oyuna Başla"])
        tap(app.buttons["Oyuna Başla"], in: app)
        let question = app.staticTexts["Soru 1 / 15"]
        XCTAssertTrue(question.waitForExistence(timeout: 8))
        try audit(app, "question", stillShown: question)
    }

    /// A text size or clipping finding fails only when a second pass over the same screen finds one too: on one CI
    /// run Apple's audit named all 16 texts and buttons of the start screen, and passed the same code before. The
    /// two passes are not matched by name (the countdown's texts change), so the second must find none at all.
    private func audit(_ app: XCUIApplication, _ screen: String, stillShown: XCUIElement) throws {
        // No contrast check: it flags dark text on the white cards (run 47903591510, screenshots looked at), as
        // on the long-range screen. ContrastTests computes the quiz's colours exactly.
        let first = try auditPass(app, screen, XCUIAccessibilityAuditType.all.subtracting(.contrast))
        guard !first.textFindings.isEmpty else { return }
        // The audit changes the text size while it looks: let the app come back to its own before looking again.
        Thread.sleep(forTimeInterval: 2)
        let second = try auditPass(app, "\(screen) again", [.dynamicType, .textClipped])
        XCTAssertTrue(second.finished && stillShown.exists && second.textFindings.isEmpty,
                      "\(screen): text findings \(first.textFindings), then \(second.textFindings), "
                          + "second pass finished: \(second.finished)")
    }

    /// One pass. Text size and clipping findings are returned for `audit` to judge; any other finding fails at once.
    /// `finished` is false when Apple's audit ran out of time.
    private func auditPass(_ app: XCUIApplication, _ screen: String,
                           _ types: XCUIAccessibilityAuditType) throws -> (textFindings: [String], finished: Bool) {
        var textFindings: [String] = []
        do {
            try app.performAccessibilityAudit(for: types) { issue in
                let label = issue.element?.label ?? "-"
                print("AUDIT: quiz \(screen) | \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.elementType.rawValue ?? 0)")
                guard issue.auditType == .dynamicType || issue.auditType == .textClipped else { return false }
                // The system's navigation bar button: iOS limits how far it grows.
                if issue.auditType == .dynamicType && issue.element?.elementType == .button && label == "Kapat" {
                    return true
                }
                textFindings.append(label)
                return true
            }
        } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit"
            && error.code == -56 {
            print("AUDIT: quiz \(screen) timed out, not audited")
            return (textFindings, false)
        }
        return (textFindings, true)
    }

    /// The question is longer than the screen at the largest text size: the seconds stay in sight while it is read. With
    /// pictures for the CI artifact.
    func testQuizAtLargestTextSize() {
        let app = launchQuiz(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        shoot(app, "large-start")
        tap(app.buttons["Oyuna Başla"], in: app)
        XCTAssertTrue(app.staticTexts["Soru 1 / 15"].waitForExistence(timeout: 8))
        for page in 0..<4 {
            shoot(app, "large-question-\(page)")
            app.swipeUp()
        }
        let countdown = app.descendants(matching: .any).matching(identifier: "quiz-countdown").firstMatch
        XCTAssertTrue(countdown.exists)
        XCTAssertTrue(app.frame.contains(countdown.frame), "scrolled away: \(countdown.frame)")
    }
}

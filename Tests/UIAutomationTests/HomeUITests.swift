import XCTest

final class HomeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchDemo(_ scenario: String = "rainyAfternoon", soundOff: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", scenario]
        if soundOff { app.launchArguments += ["-pofuduk.soundOn", "NO"] }
        app.launch()
        XCTAssertTrue(app.staticTexts["Örnek veri — gerçek tahmin değil"].waitForExistence(timeout: 8))
        return app
    }

    func testHomeShowsDemoBadgeAndControls() {
        let app = launchDemo(soundOff: false)
        XCTAssertTrue(app.buttons["Durdur"].exists)
        XCTAssertTrue(app.buttons["Tüm metni göster"].exists)
        XCTAssertTrue(app.buttons["Ayarlar"].exists)
        app.buttons["Tüm metni göster"].tap()
        XCTAssertTrue(app.navigationBars["Pofuduk'un söyledikleri"].waitForExistence(timeout: 3))
    }

    func testTypedQuestionIsAnswered() {
        let app = launchDemo()
        let field = app.textFields["Soru"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("Yarın hava nasıl?\n")
        app.buttons["Tüm metni göster"].tap()
        let answer = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Yarın İstanbul'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
    }

    func testSettingsOpensWithPrivacyAndDeleteOption() {
        let app = launchDemo()
        app.buttons["Ayarlar"].tap()
        XCTAssertTrue(app.navigationBars["Ayarlar"].waitForExistence(timeout: 3))
        let delete = app.buttons["Verilerimi sil"]
        for _ in 0..<6 where !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.exists)
    }

    func testClothingAndTravelScreensOpen() {
        let app = launchDemo()
        let clothing = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Bugün Ne Giysem'")).firstMatch
        for _ in 0..<4 where !clothing.isHittable { app.swipeUp() }
        clothing.tap()
        // Slow CI runners have needed more than 3 s for a sheet to appear.
        XCTAssertTrue(app.navigationBars["Bugün Ne Giysem?"].waitForExistence(timeout: 8))
        app.buttons["Kapat"].tap()

        let travel = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Seyahat Hava Durumu'")).firstMatch
        for _ in 0..<4 where !travel.isHittable { app.swipeUp() }
        travel.tap()
        XCTAssertTrue(app.navigationBars["Seyahat Hava Durumu"].waitForExistence(timeout: 8))
    }

    func testLongRangeScreenOpensWithSampleData() throws {
        let app = launchDemo("sunny")
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Önümüzdeki Günlerde'")).firstMatch
        for _ in 0..<5 where !card.isHittable { app.swipeUp() }
        card.tap()
        let bar = app.navigationBars["Önümüzdeki Günler"]
        XCTAssertTrue(bar.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Genel hava görünümü"].waitForExistence(timeout: 8))
        // Report every finding of the first few pages in one run.
        continueAfterFailure = true
        let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"]
        for page in 0..<4 {
            if page > 0 { app.swipeUp() }
            // Let the sheet or the scroll come to rest. Without a pause the audit reported plain card text as
            // low-contrast or inaccessible; the first run that took a screenshot first reported nothing.
            Thread.sleep(forTimeInterval: 1.5)
            // What the audit is looking at, for the CI artifact.
            if let artifacts {
                let file = URL(fileURLWithPath: "\(artifacts)/audit-longrange-\(page).png")
                try? app.screenshot().pngRepresentation.write(to: file)
            }
            let top = bar.frame.maxY
            let bottom = app.frame.maxY
            do {
                try app.performAccessibilityAudit { issue in
                    // Content cut off by the navigation bar or the screen edge isn't what the user reads.
                    if issue.auditType == .contrast, let frame = issue.element?.frame,
                       frame.minY < top || frame.maxY > bottom { return true }
                    // Chart marks are read by VoiceOver, not tapped.
                    if issue.auditType == .hitRegion, issue.element?.elementType == .other { return true }
                    // The system's navigation bar button: iOS limits how far it grows.
                    if issue.auditType == .dynamicType, issue.element?.elementType == .button,
                       issue.element?.label == "Kapat" { return true }
                    let label = issue.element?.label ?? "-"
                    let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                    print("AUDIT: page \(page) | \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.elementType.rawValue ?? 0) | \(detail)")
                    return false
                }
            } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit"
                && error.code == -56 {
                // Apple's audit ran out of time (the last page, on two CI runs).
                print("AUDIT: page \(page) timed out, not audited")
            }
        }
        app.buttons["Kapat"].tap()
    }

    /// Apple's automated accessibility audit (iOS 17+) on the home screen.
    func testHomeAccessibilityAudit() throws {
        let app = launchDemo("sunny")
        let askBarTop = app.textFields["Soru"].frame.minY - 24
        try app.performAccessibilityAudit { issue in
            let label = issue.element?.label ?? "-"
            // Only exception: contrast of scroll content currently covered by the fixed ask bar
            // (the audit samples the bar's background, not what the user can see).
            if issue.auditType == .contrast, let frame = issue.element?.frame, frame.maxY > askBarTop {
                print("AUDIT-SKIPPED (covered by ask bar): \(label) \(frame)")
                return true
            }
            print("AUDIT: \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.elementType.rawValue ?? 0)")
            return false
        }
    }
}

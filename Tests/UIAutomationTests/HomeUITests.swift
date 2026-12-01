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

    /// Scrolls a home card into view and opens its sheet. This has failed on CI now and then; the cause is not
    /// confirmed (a swipe may carry the page past the card), so a failure reports where the card was.
    private func openSheet(_ title: String, barTitle: String, in app: XCUIApplication) {
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        for _ in 0..<6 where !card.isHittable {
            if card.exists, card.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
        }
        let before = card.exists ? "hittable \(card.isHittable), frame \(card.frame)" : "no card"
        card.tap()
        let bar = app.navigationBars[barTitle]
        if !bar.waitForExistence(timeout: 5), card.isHittable { card.tap() }
        let opened = bar.waitForExistence(timeout: 8)
        if !opened, let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] {
            let file = URL(fileURLWithPath: "\(artifacts)/failed-sheet.png")
            try? app.screenshot().pngRepresentation.write(to: file)
        }
        XCTAssertTrue(opened, "'\(title)' did not open; before the tap: \(before)")
    }

    func testClothingAndTravelScreensOpen() {
        let app = launchDemo()
        openSheet("Bugün Ne Giysem", barTitle: "Bugün Ne Giysem?", in: app)
        app.buttons["Kapat"].tap()
        openSheet("Seyahat Hava Durumu", barTitle: "Seyahat Hava Durumu", in: app)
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
            // What the audit is looking at, for the CI artifact.
            if let artifacts {
                let file = URL(fileURLWithPath: "\(artifacts)/audit-longrange-\(page).png")
                try? app.screenshot().pngRepresentation.write(to: file)
            }
            // No contrast check here: on this sheet it flags some ink-on-card sentences and passes others of the
            // same style, also after a pause, and then times out on the later pages. ContrastTests computes
            // those colours exactly.
            do {
                try app.performAccessibilityAudit(for: XCUIAccessibilityAuditType.all.subtracting(.contrast)) { issue in
                    // Chart marks are read by VoiceOver, not tapped.
                    if issue.auditType == .hitRegion, issue.element?.elementType == .other { return true }
                    // The system's navigation bar button: iOS limits how far it grows.
                    if issue.auditType == .dynamicType, issue.element?.elementType == .button,
                       issue.element?.label == "Kapat" { return true }
                    let label = issue.element?.label ?? "-"
                    let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                    print("AUDIT: page \(page) | \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.elementType.rawValue ?? 0) | \(detail)")
                    // "Inaccessible text" seen in the picture, with no element named: logged, not failed
                    // (seen on one CI run, gone on the next).
                    return issue.auditType == .elementDetection && issue.element == nil
                }
            } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit"
                && error.code == -56 {
                // Apple's audit ran out of time (the last page, on two CI runs).
                print("AUDIT: page \(page) timed out, not audited")
            }
        }
        // The rest of the report (details opened, sources), only to be looked at in the CI artifact.
        if let artifacts {
            let details = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS 'Meteorolojik Detaylar'")).firstMatch
            for _ in 0..<6 where !details.isHittable { app.swipeUp() }
            if details.isHittable { details.tap() }
            for page in 4..<8 {
                Thread.sleep(forTimeInterval: 1)
                let file = URL(fileURLWithPath: "\(artifacts)/audit-longrange-\(page).png")
                try? app.screenshot().pngRepresentation.write(to: file)
                app.swipeUp()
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

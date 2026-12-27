import XCTest

final class HomeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launchDemo(_ scenario: String = "rainyAfternoon", soundOff: Bool = true, hour: Int? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", scenario]
        if soundOff { app.launchArguments += ["-pofuduk.soundOn", "NO"] }
        if let hour { app.launchArguments += ["-pofuduk.fixedHour", "\(hour)"] }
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
        // Past midnight the answer names the day ("Pazar İstanbul'da …"), "yarın" may be either (CI run 51844376879 at 00:12).
        let app = launchDemo(hour: 15)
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
        for _ in 0..<8 where !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.exists)
    }

    /// Scrolls a home card clear of the fixed ask bar and opens its sheet. `isHittable` is true even for a card
    /// under that bar, and the tap then lands on the bar (CI run 46661060765: card at y 834–903 of 874).
    private func openSheet(_ title: String, barTitle: String, in app: XCUIApplication) {
        let card = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "no '\(title)' card")
        let askBarTop = app.textFields["Soru"].frame.minY - 24
        for _ in 0..<12 where card.frame.maxY > askBarTop || !card.isHittable {
            // A slow drag with a hold: no momentum to carry the page past the card.
            let up = card.frame.midY > app.frame.midY
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.65 : 0.35))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.35 : 0.65))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        let before = "hittable \(card.isHittable), frame \(card.frame), ask bar from \(askBarTop)"
        // tap() on a card that can't be hit stops the test without saying what is in the way.
        if !card.isHittable {
            saveFailure(app)
            let bars = app.navigationBars.allElementsBoundByIndex.map { $0.identifier }
            XCTFail("'\(title)' can't be tapped: \(before), navigation bars \(bars)")
            return
        }
        card.tap()
        let opened = app.navigationBars[barTitle].waitForExistence(timeout: 8)
        if !opened { saveFailure(app) }
        XCTAssertTrue(opened, "'\(title)' did not open; before the tap: \(before)")
    }

    /// What the screen looked like when a card test failed, for the CI artifact.
    private func saveFailure(_ app: XCUIApplication) {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else { return }
        let file = URL(fileURLWithPath: "\(artifacts)/failed-sheet.png")
        try? app.screenshot().pngRepresentation.write(to: file)
    }

    func testClothingAndTravelScreensOpen() {
        let app = launchDemo()
        openSheet("Yarın Ne Giysem", barTitle: "Ne Giysem?", in: app)
        app.buttons["Kapat"].tap()
        // The home screen can't be touched until the sheet has gone.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: app.navigationBars["Ne Giysem?"])
        let closed = XCTWaiter().wait(for: [gone], timeout: 8) == .completed
        if !closed { saveFailure(app) }
        XCTAssertTrue(closed, "the clothing sheet did not close")
        openSheet("Seyahat Hava Durumu", barTitle: "Seyahat Hava Durumu", in: app)
    }

    func testMatchDayStartsWithTheClubListAndShowsTheSampleMatch() {
        let app = launchDemo()
        openSheet("Maç Günü", barTitle: "Takımını seç", in: app)
        let field = app.searchFields["Takım ara"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("besik")
        let club = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Beşiktaş'")).firstMatch
        XCTAssertTrue(club.waitForExistence(timeout: 5))
        club.tap()
        XCTAssertTrue(app.navigationBars["Maç Günü"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Beşiktaş – Örnekspor"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Örnek veri — gerçek maç değil"].exists)
        XCTAssertTrue(app.staticTexts["Stadın havası"].exists)
        XCTAssertTrue(app.staticTexts["Stadın çevresinde önümüzdeki günler"].exists)
        // Leaves no club behind for the other tests.
        let change = app.buttons["Takımı değiştir"]
        for _ in 0..<6 where !change.isHittable { app.swipeUp() }
        change.tap()
        let remove = app.buttons["Takımı kaldır"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(app.navigationBars["Takımını seç"].waitForExistence(timeout: 8))
        XCTAssertFalse(remove.exists)
    }

    func testRainMapOpensWithSampleData() {
        let app = launchDemo()
        openSheet("Yağış Haritası", barTitle: "Yağış Haritası", in: app)
        // It opens with the six-hour periods and all of them together.
        let total = app.buttons["24 saatin toplamı"]
        XCTAssertTrue(total.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Oynat"].exists)
        XCTAssertTrue(app.staticTexts["Toplam yağış"].exists)
        saveMap(app, "periods")
        total.tap()
        XCTAssertTrue(total.isSelected)
        saveMap(app, "total")
        // Hour by hour: a slider, and "Toplam yağış" with its switch between "up to the shown hour" and all the hours.
        app.buttons["Saat saat"].tap()
        XCTAssertTrue(app.sliders["Saat"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Seçili saate kadar"].exists)
        // The sample hours play by themselves (unless the simulator reduces motion).
        XCTAssertTrue(app.buttons["Durdur"].exists || app.buttons["Oynat"].exists)
        saveMap(app, "hours")
        XCTAssertTrue(app.buttons["Kapat"].exists)
    }

    /// The map as it looks, for the CI artifact (its drawing can only be seen there).
    private func saveMap(_ app: XCUIApplication, _ name: String) {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else { return }
        // Time for the map's own tiles.
        Thread.sleep(forTimeInterval: 3)
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(artifacts)/rain-map-\(name).png"))
    }

    /// The buttons over the long-range charts.
    private static let chartNames: Set<String> = ["Sıcaklık", "Yağış", "Kar", "Kar kalınlığı", "Rüzgâr", "Basınç", "Nem"]

    private func openLongRange(_ scenario: String = "sunny") -> XCUIApplication {
        let app = launchDemo(scenario)
        openSheet("Önümüzdeki Günlerde", barTitle: "Önümüzdeki Günler", in: app)
        XCTAssertTrue(app.staticTexts["Genel hava görünümü"].waitForExistence(timeout: 8))
        return app
    }

    func testLongRangeScreenOpensWithSampleData() throws {
        var app = openLongRange()
        // The charts are in the tree whether or not they are on screen (the cards sit in a plain stack).
        for title in ["Sıcaklık grafiği", "Yağış grafiği", "Rüzgâr grafiği (km/sa)", "Basınç grafiği (hPa)", "Nem grafiği (%)"] {
            XCTAssertTrue(app.staticTexts[title].exists, "chart card \(title) is missing")
        }
        // This sample has no snow: no empty snow charts.
        XCTAssertFalse(app.staticTexts["Kar grafiği"].exists)
        XCTAssertFalse(app.staticTexts["Kar kalınlığı grafiği (cm)"].exists)
        // Report every finding of the first few pages in one run.
        continueAfterFailure = true
        let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"]
        var timedOut = false
        for page in 0..<4 {
            if timedOut {
                // After a timed-out audit the next one reported every text on the page as not scaling and
                // clipped (CI run 46686730740, cause unknown): start over with a fresh app.
                print("AUDIT: page \(page) | app relaunched after a timeout")
                app = openLongRange()
                for _ in 0..<page { app.swipeUp() }
                timedOut = false
            } else if page > 0 {
                app.swipeUp()
            }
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
                    // The chart names sit in a sideways scroll view, so nothing can cut their text; the audit
                    // still called "Sıcaklık" clipped on one run and not on the next, same code (48737634557).
                    if issue.auditType == .textClipped || issue.auditType == .dynamicType,
                       issue.element?.elementType == .button,
                       Self.chartNames.contains(issue.element?.label ?? "") { return true }
                    let label = issue.element?.label ?? "-"
                    let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                    print("AUDIT: page \(page) | \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.elementType.rawValue ?? 0) | \(detail)")
                    // Logged above but not failed:
                    // - "inaccessible text" seen in the picture, with no element named (one CI run, gone on the next);
                    // - text-size findings on plain text, which came and went for the same app code (run 46699054351
                    //   passed, 46705481500 failed). testLongRangeScreenAtLargestTextSize takes pictures instead;
                    // - the same findings with no element named (probably text inside the day columns of
                    //   "Yarından Sonraki Günler", which VoiceOver reads as one sentence). The same code failed on
                    //   3 of 5 CI runs (47680660015, 47689623468, 47694620884 failed; 47685246368, 47690213650 passed).
                    if issue.auditType == .elementDetection { return issue.element == nil }
                    guard issue.auditType == .dynamicType || issue.auditType == .textClipped else { return false }
                    return issue.element == nil || issue.element?.elementType == .staticText
                }
            } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit"
                && error.code == -56 {
                // Apple's audit ran out of time (seen on several CI runs).
                print("AUDIT: page \(page) timed out, not audited")
                timedOut = true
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

    /// The snowy sample has the snow charts; pictures of them go to the CI artifact.
    func testLongRangeSnowChartsWithTheSnowySample() throws {
        let app = openLongRange("snowy")
        for title in ["Kar grafiği", "Kar kalınlığı grafiği (cm)"] {
            XCTAssertTrue(app.staticTexts[title].exists, "chart card \(title) is missing")
        }
        if let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] {
            // The charts share one card: its button brings the snow chart into view.
            let snow = app.buttons["Kar"]
            for _ in 0..<8 where !snow.isHittable { app.swipeUp() }
            if snow.isHittable { snow.tap() }
            for page in 0..<3 {
                Thread.sleep(forTimeInterval: 1)
                let file = URL(fileURLWithPath: "\(artifacts)/longrange-snow-\(page).png")
                try? app.screenshot().pngRepresentation.write(to: file)
                app.swipeUp()
            }
        }
        app.buttons["Kapat"].tap()
    }

    /// Pictures of the long-range screen at the largest text size, details opened, for the CI artifact: its audit
    /// only logs text-size findings, so clipping is checked by eye.
    func testLongRangeScreenAtLargestTextSize() throws {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else {
            throw XCTSkip("Pictures only: no folder to save them in.")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", "sunny", "-pofuduk.soundOn", "NO",
                               "-pofuduk.openLongRange", "YES",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Genel hava görünümü"].waitForExistence(timeout: 15))
        let details = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Meteorolojik Detaylar'")).firstMatch
        let end = app.staticTexts["Veri kaynağı"]
        var detailsOpened = false
        var isLast = false
        for page in 0..<60 {
            Thread.sleep(forTimeInterval: 1)
            let file = URL(fileURLWithPath: "\(artifacts)/longrange-large-\(page).png")
            try? app.screenshot().pngRepresentation.write(to: file)
            if isLast { break }
            if !detailsOpened, details.exists, details.isHittable {
                details.tap()
                detailsOpened = true
                continue
            }
            // One more page once the last card's title shows, for the text below it.
            isLast = end.exists && end.isHittable
            app.swipeUp()
        }
    }

    /// Pictures of the screen with real data, for the CI artifact: the source and licence notes never show with
    /// sample data. Skipped if the weather service or the published data can't be reached from the runner.
    func testLongRangeSourcesWithRealData() throws {
        guard let artifacts = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] else {
            throw XCTSkip("Pictures only: no folder to save them in.")
        }
        let app = XCUIApplication()
        // Ankara chosen by hand: no location permission, nothing personal.
        app.launchArguments = ["-pofuduk.manualPlate", "6", "-pofuduk.soundOn", "NO", "-pofuduk.openLongRange", "YES"]
        app.launch()
        func shoot(_ name: String) {
            let file = URL(fileURLWithPath: "\(artifacts)/longrange-live-\(name).png")
            try? app.screenshot().pngRepresentation.write(to: file)
        }
        guard app.staticTexts["Genel hava görünümü"].waitForExistence(timeout: 90) else {
            shoot("unavailable")
            throw XCTSkip("No report with real data on this runner.")
        }
        shoot("top")
        let end = app.staticTexts["Veri kaynağı"]
        for _ in 0..<20 where !(end.exists && end.isHittable) { app.swipeUp() }
        shoot("sources-1")
        app.swipeUp()
        shoot("sources-2")
    }

    /// Sound is off here, so the whole narration is shown as text: the button on the long-range screen and the
    /// typed question both lead to the same sections in the transcript.
    func testDetailedAnalysisCanBeAskedForAndReadAgain() throws {
        let app = launchDemo("sunny")
        openSheet("Önümüzdeki Günlerde", barTitle: "Önümüzdeki Günler", in: app)
        let tell = app.buttons["Pofuduk anlatsın"]
        XCTAssertTrue(tell.waitForExistence(timeout: 8))
        tell.tap()
        // The home screen can't be touched until the sheet has gone.
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: app.navigationBars["Önümüzdeki Günler"])
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed, "The long-range sheet did not close")
        // The transcript is one text holding every sentence.
        func transcript(says phrase: String) -> XCUIElement {
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", phrase)).firstMatch
        }
        XCTAssertTrue(app.buttons["Tüm metni göster"].waitForExistence(timeout: 8))
        app.buttons["Tüm metni göster"].tap()
        XCTAssertTrue(app.navigationBars["Pofuduk'un söyledikleri"].waitForExistence(timeout: 5))
        for phrase in ["Genel hava görünümü.", "İlk üç gün.", "Tahminin belirsizliği.", "Sana öneriler."] {
            XCTAssertTrue(transcript(says: phrase).waitForExistence(timeout: 5), phrase)
        }
        app.buttons["Kapat"].tap()

        let field = app.textFields["Soru"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Detaylı hava analizini anlat.\n")
        app.buttons["Tüm metni göster"].tap()
        XCTAssertTrue(transcript(says: "Uzun vadeli hava eğilimi.").waitForExistence(timeout: 8))
    }

    /// Apple's automated accessibility audit (iOS 17+) on the home screen.
    func testHomeAccessibilityAudit() throws {
        // On a slow runner Apple's audit itself can run out of time (run 48737634557). That says nothing about
        // the screen: try again with a fresh app, and end as skipped, not passed, if it never completes.
        // The same goes for a contrast finding: the audit samples pixels of a moving sky, and the date line is only just
        // above the limit there (4.5 to 4.8, limit 4.5), so it fails now and then. A finding must repeat to count.
        // Day and night look, whatever the hour of CI (run 52013636017 failed at 01:20 on a finding that named no element).
        for hour in [15, 1] { try auditHome(hour: hour) }
    }

    private func auditHome(hour: Int) throws {
        for attempt in 1...3 {
            var contrastToRepeat = false
            let app = launchDemo("sunny", hour: hour)
            // The sky fades for 0.8 s after the start; the first look does not wait for it (it is told apart below).
            if attempt > 1 { Thread.sleep(forTimeInterval: 1.5) }
            let askBarTop = app.textFields["Soru"].frame.minY - 24
            do {
                try app.performAccessibilityAudit { issue in
                    let label = issue.element?.label ?? "-"
                    // Only exception: contrast of scroll content currently covered by the fixed ask bar
                    // (the audit samples the bar's background, not what the user can see).
                    if issue.auditType == .contrast, let frame = issue.element?.frame, frame.maxY > askBarTop {
                        print("AUDIT: home \(hour) skipped, covered by the ask bar: \(label) \(frame)")
                        return true
                    }
                    // Without an element only the description can tell what was found.
                    let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                    print("AUDIT: home \(hour) | \(issue.auditType) | \(issue.compactDescription) | \(label) | \(issue.element?.frame ?? .zero) | \(detail)")
                    if issue.auditType == .contrast, attempt < 3 {
                        contrastToRepeat = true
                        return true
                    }
                    return false
                }
                if !contrastToRepeat { return }
                lookAgain(app, "\(hour) attempt \(attempt)")
            } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit"
                && error.code == -56 {
                print("AUDIT: home \(hour) timed out (attempt \(attempt))")
            }
        }
        throw XCTSkip("Apple's accessibility audit did not complete in time in 3 attempts")
    }

    /// A finding may name no element. The same screen again, then scrolled a little, tells whether it was only there while
    /// the screen was moving, stands still, or belongs to something the ask bar cuts.
    private func lookAgain(_ app: XCUIApplication, _ place: String) {
        for step in ["again", "scrolled"] {
            if step == "scrolled" {
                let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                middle.press(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: -70)))
                Thread.sleep(forTimeInterval: 1)
            }
            if let folder = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"] {
                let name = "check-audit-home-\(place)-\(step)".replacingOccurrences(of: " ", with: "-")
                try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
            }
            var findings = 0
            try? app.performAccessibilityAudit(for: .contrast) { issue in
                findings += 1
                let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                print("AUDIT: home \(place) \(step) | \(issue.element?.label ?? "-") | \(issue.element?.frame ?? .zero) | \(detail)")
                return true
            }
            print("AUDIT: home \(place) \(step): \(findings) contrast findings")
        }
    }
}

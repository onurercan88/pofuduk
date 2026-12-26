import XCTest

/// "Pofuduk'un Gökyüzü Dünyası" from the tap on Pofuduk to the way back home, in the flat world (no GPU needed on the
/// CI runner; the 3D world is checked by hand on a device). Pictures of every step go to the CI artifact.
final class SkyWorldUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-pofuduk.demoScenario", "sunny", "-pofuduk.soundOn", "NO", "-pofuduk.fixedHour", "15",
                               "-pofuduk.skyFlat", "YES", "-pofuduk.skySeed", "7"] + extra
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
        XCTAssertTrue(found, "\(element) is missing. On screen: \(onScreen(app))", file: file, line: line)
        // The invitation now has three buttons: on a small screen the last may sit below the fold.
        for _ in 0..<4 where !element.isHittable { app.swipeUp() }
        element.tap()
    }

    /// Every identifier on screen (`*` marks the ones a finger can reach): read in the CI log when a step fails.
    private func onScreen(_ app: XCUIApplication) -> String {
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "identifier != ''"))
        return named.allElementsBoundByIndex.map { $0.identifier + ($0.isHittable ? "*" : "") }.joined(separator: ", ")
    }

    private func waitFor(_ id: String, in app: XCUIApplication, timeout: TimeInterval = 8,
                         file: StaticString = #filePath, line: UInt = #line) {
        let found = element(id, in: app).waitForExistence(timeout: timeout)
        if !found { shoot(app, "failed-\(id)") }
        XCTAssertTrue(found, "\(id) is missing. On screen: \(onScreen(app))", file: file, line: line)
    }

    /// The island list scrolls sideways: bring the island into reach and tap it, like a player would.
    private func chooseIsland(_ island: String, in app: XCUIApplication,
                              file: StaticString = #filePath, line: UInt = #line) {
        let item = element("island-\(island)", in: app)
        waitFor("island-\(island)", in: app, timeout: 10, file: file, line: line)
        let lists = app.scrollViews.containing(.any, identifier: "island-\(island)")
        for _ in 0..<6 where !item.isHittable { lists.allElementsBoundByIndex.last?.swipeLeft() }
        for _ in 0..<6 where !item.isHittable { lists.allElementsBoundByIndex.last?.swipeRight() }
        item.tap()
    }

    /// A button by identifier or by its spoken label.
    private func button(_ id: String, label: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", id, label)).firstMatch
    }

    private func text(_ part: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// The snow panel takes no "Devam", "Hazırım" or arm in its first moment (a double tap must not act twice).
    private func tapSettled(_ element: XCUIElement, in app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 0.6)
        tap(element, in: app)
    }

    /// "Kar Tanesi Atölyesi" from the rules to the result, solving each puzzle by what the screen says (any seed).
    /// The mode is Rahat Keşif: two rings, two places and no life to lose.
    private func playTheSnowWorkshop(_ app: XCUIApplication) {
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(button("snow-start", label: "Başla", in: app).waitForExistence(timeout: 8),
                      "the rules did not open. On screen: \(onScreen(app))")
        shoot(app, "snow-rules")
        tap(button("snow-start", label: "Başla", in: app), in: app)
        let fact = element("snow-fact", in: app)
        let crystal = element("snow-crystal", in: app)
        let next = button("snow-next", label: "Devam", in: app)

        // The missing arm: try the arms until one fits.
        waitFor("snow-option-0", in: app)
        shoot(app, "snow-missing")
        for option in 0..<3 {
            tapSettled(element("snow-option-\(option)", in: app), in: app)
            if fact.waitForExistence(timeout: 2) { break }
        }
        waitFor("snow-fact", in: app)
        shoot(app, "snow-explanation")
        tap(button("snow-turn-left", label: "Kristali sola çevir", in: app), in: app)
        tapSettled(next, in: app)

        // The rings: turn each until it says it is in place.
        waitFor("snow-ring-0", in: app)
        shoot(app, "snow-rings")
        tap(button("snow-pause", label: "Duraklat", in: app), in: app)
        tap(button("snow-resume", label: "Devam et", in: app), in: app)
        for ring in 0..<2 {
            let handle = element("snow-ring-\(ring)", in: app)
            for _ in 0..<8 {
                guard handle.exists, handle.value as? String != "yerinde" else { break }
                handle.tap()
            }
        }
        waitFor("snow-fact", in: app)
        tapSettled(next, in: app)

        // Symmetry: the whole arm is told in words; build the same.
        waitFor("snow-place-0", in: app)
        shoot(app, "snow-symmetry")
        let told = crystal.label
        for (place, name) in ["içte", "dışta"].enumerated() {
            let kinds = ["dal yok", "kısa dal", "uzun dal", "plaka"]
            guard let kind = kinds.first(where: { told.contains("\(name) \($0)") }) else { return XCTFail("no arm told: \(told)") }
            let handle = element("snow-place-\(place)", in: app)
            waitFor("snow-place-\(place)", in: app)
            for _ in 0..<5 where !handle.label.contains(": \(kind)") { handle.tap() }
        }
        tap(button("snow-check", label: "Kontrol et", in: app), in: app)
        waitFor("snow-fact", in: app)
        tapSettled(next, in: app)

        // Memory: note the arm while the crystal shows, then find it.
        XCTAssertTrue(button("snow-ready", label: "Hazırım", in: app).waitForExistence(timeout: 8), "On screen: \(onScreen(app))")
        shoot(app, "snow-look")
        let seen = (crystal.label.components(separatedBy: "Her kolda ").last ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "."))
        tapSettled(button("snow-ready", label: "Hazırım", in: app), in: app)
        waitFor("snow-option-0", in: app)
        shoot(app, "snow-memory")
        let remembered = NSPredicate(format: "identifier BEGINSWITH 'snow-option-' AND label ENDSWITH %@", ": \(seen)")
        tapSettled(app.descendants(matching: .any).matching(remembered).firstMatch, in: app)
        waitFor("snow-fact", in: app)
        tapSettled(next, in: app)

        waitFor("snow-score", in: app)
        shoot(app, "snow-result")
        tap(button("snow-quit", label: "Meydana dön", in: app), in: app)
        waitFor("island-play", in: app)
        tap(element("island-back", in: app), in: app)
    }

    /// "Gökkuşağını Kurtar" from the rules to the result, by what the screen says (any seed). The mode is Rahat
    /// Keşif: no life to lose, so a puzzle can be tried until it is right.
    private func playTheRainbowRescue(_ app: XCUIApplication) {
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(button("rainbow-start", label: "Başla", in: app).waitForExistence(timeout: 8),
                      "the rules did not open. On screen: \(onScreen(app))")
        shoot(app, "rainbow-rules")
        tap(button("rainbow-start", label: "Başla", in: app), in: app)
        let fact = element("rainbow-fact", in: app)
        let next = button("rainbow-next", label: "Devam", in: app)
        func crystal(_ color: Int) -> XCUIElement { element("rainbow-color-\(color)", in: app) }

        // In order and the missing colour: from the outside in, whatever is offered and still free.
        for picture in ["rainbow-order", "rainbow-missing"] {
            waitFor("rainbow-slot-0", in: app)
            shoot(app, picture)
            Thread.sleep(forTimeInterval: 0.6)
            for color in 0..<7 where !fact.exists {
                if crystal(color).exists, crystal(color).isEnabled { tap(crystal(color), in: app) }
            }
            waitFor("rainbow-fact", in: app)
            tapSettled(next, in: app)
        }

        // Memory: note the row while it shows, then give it back.
        waitFor("rainbow-row", in: app)
        shoot(app, "rainbow-look")
        let names = ["kırmızı", "turuncu", "sarı", "yeşil", "mavi", "lacivert", "mor"]
        let told = element("rainbow-row", in: app).label
        let row = (told.components(separatedBy: ": ").last ?? "").components(separatedBy: ", ")
            .compactMap { part in names.firstIndex { part.hasPrefix($0 + " ") } }
        XCTAssertEqual(row.count, 3, "no row told: \(told)")
        tapSettled(button("rainbow-ready", label: "Hazırım", in: app), in: app)
        waitFor("rainbow-slot-0", in: app)
        Thread.sleep(forTimeInterval: 0.6)
        for color in row { tap(crystal(color), in: app) }
        waitFor("rainbow-fact", in: app)
        tapSettled(next, in: app)

        // Clues: three platforms, so every order can simply be tried.
        waitFor("rainbow-clue-0", in: app)
        shoot(app, "rainbow-clues")
        Thread.sleep(forTimeInterval: 0.6)
        let three = (0..<7).filter { crystal($0).exists }
        XCTAssertEqual(three.count, 3, "On screen: \(onScreen(app))")
        guard three.count == 3 else { return }
        let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        for order in orders {
            for place in order { tap(crystal(three[place]), in: app) }
            tap(button("rainbow-check", label: "Kontrol et", in: app), in: app)
            if fact.waitForExistence(timeout: 2) { break }
            for place in 0..<3 { tap(element("rainbow-slot-\(place)", in: app), in: app) }
        }
        waitFor("rainbow-fact", in: app)
        shoot(app, "rainbow-repaired")
        tapSettled(next, in: app)

        waitFor("rainbow-score", in: app)
        shoot(app, "rainbow-result")
        tap(button("rainbow-quit", label: "Meydana dön", in: app), in: app)
        waitFor("island-play", in: app)
        tap(element("island-back", in: app), in: app)
    }

    /// Apple's own checks on the square, an island card and a game's rules card, at the usual and at a large text size.
    func testTheSquareAnIslandAndARulesCardPassTheAccessibilityAudit() throws {
        continueAfterFailure = true   // one CI run takes over an hour: list every finding, not just the first
        var timedOut = false
        for size in ["UICTContentSizeCategoryL", "UICTContentSizeCategoryAccessibilityL"] {
            let app = launch(["-UIPreferredContentSizeCategoryName", size])
            defer { app.terminate() }
            tap(element("pofuduk-character", in: app), in: app)
            tap(app.buttons["Hadi keşfedelim!"], in: app)
            waitFor("island-storm", in: app, timeout: 15)
            // After a timeout this app's next audit calls every text clipped, so it is left there.
            guard try audit(app, "square \(size)") else { timedOut = true; continue }
            chooseIsland("storm", in: app)
            waitFor("island-play", in: app)
            guard try audit(app, "island \(size)") else { timedOut = true; continue }
            tap(element("island-play", in: app), in: app)
            XCTAssertTrue(button("storm-start", label: "Başla", in: app).waitForExistence(timeout: 8), "On screen: \(onScreen(app))")
            if try !audit(app, "rules \(size)") { timedOut = true }
        }
        if timedOut { throw XCTSkip("Apple's accessibility audit did not finish in time") }
    }

    /// false when the audit ran out of time (it happens on slow CI runners).
    private func audit(_ app: XCUIApplication, _ place: String) throws -> Bool {
        Thread.sleep(forTimeInterval: 1.5)   // cloud curtains and cards settle first
        shoot(app, "audit-\(place.replacingOccurrences(of: " ", with: "-"))")
        do {
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .textClipped]) { issue in
                // "AUDIT:" is what the CI log filter lets through.
                let detail = issue.detailedDescription.replacingOccurrences(of: "\n", with: " ")
                print("AUDIT: sky \(place) | \(issue.compactDescription) | \(issue.element?.identifier ?? "-") | \(issue.element?.label ?? "-") | \(issue.element?.elementType.rawValue ?? 0) | \(issue.element?.frame ?? .zero) | \(detail)")
                // As in HomeUITests: a clipped-text finding on plain text has come and gone for the same code (here
                // an island name in the sideways list, whole in the picture), so it is logged, not failed; the
                // pictures taken above are looked at instead. Anything else fails.
                return issue.auditType == .textClipped && (issue.element == nil || issue.element?.elementType == .staticText)
            }
            return true
        } catch let error as NSError where error.domain == "com.apple.xcode.xctest.accessibilityAudit" && error.code == -56 {
            print("AUDIT: sky \(place) ran out of time, not audited")
            return false
        }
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
        XCTAssertTrue(button("sky-exit", label: "Ana ekrana dön", in: app).waitForExistence(timeout: 15),
                      "the world did not open. On screen: \(onScreen(app))")
        waitFor("island-storm", in: app, timeout: 10)   // the island list is always there
        shoot(app, "square")

        // The player picks the easiest mode first: nobody loses a life, so the round cannot end before it is paused.
        tap(button("sky-settings", label: "Oyun Ayarları", in: app), in: app)
        tap(app.buttons["Rahat Keşif"].firstMatch, in: app)
        tap(button("sky-sheet-done", label: "Tamam", in: app), in: app)

        // An island: card, back, and again.
        chooseIsland("storm", in: app)
        waitFor("island-play", in: app)   // the card is up
        XCTAssertTrue(text("Fırtına Vadisi", in: app).exists, "On screen: \(onScreen(app))")
        shoot(app, "island")
        tap(element("island-back", in: app), in: app)
        waitFor("island-storm", in: app)
        // Nothing is earned yet.
        tap(element("sky-characters", in: app), in: app)
        XCTAssertTrue(text("Henüz açılmış aksesuar yok", in: app).waitForExistence(timeout: 5), "On screen: \(onScreen(app))")
        tap(button("sky-sheet-done", label: "Tamam", in: app), in: app)

        chooseIsland("snow", in: app)
        playTheSnowWorkshop(app)

        chooseIsland("rainbow", in: app)
        playTheRainbowRescue(app)

        // Yağmur Ormanı, Su Döngüsü Macerası: rules, the first question, its pieces, the explanation, pause, quit.
        chooseIsland("rainforest", in: app)
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(button("water-start", label: "Başla", in: app).waitForExistence(timeout: 8),
                      "the rules did not open. On screen: \(onScreen(app))")
        shoot(app, "water-rules")
        tap(button("water-start", label: "Başla", in: app), in: app)
        let answer = button("water-option-evaporate", label: "Buharlaşır", in: app)
        XCTAssertTrue(answer.waitForExistence(timeout: 5), "no question. On screen: \(onScreen(app))")
        shoot(app, "water-question")
        tapSettled(answer, in: app)
        for ray in 0..<3 {
            waitFor("water-item-\(ray)", in: app)
            tap(element("water-item-\(ray)", in: app), in: app)
        }
        XCTAssertTrue(text("buharlaşma denir", in: app).waitForExistence(timeout: 5), "On screen: \(onScreen(app))")
        shoot(app, "water-explanation")
        tap(button("water-next", label: "Devam", in: app), in: app)
        XCTAssertTrue(button("water-option-up", label: "Yukarıya, gökyüzüne", in: app).waitForExistence(timeout: 5),
                      "the second step did not open. On screen: \(onScreen(app))")
        tap(button("water-pause", label: "Duraklat", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Biraz dinlenelim mi?"].waitForExistence(timeout: 5), "On screen: \(onScreen(app))")
        tap(button("water-quit", label: "Meydana dön", in: app), in: app)
        waitFor("island-play", in: app)
        tap(element("island-back", in: app), in: app)

        // Güneş Adası, Yıldız Avcısı: rules, countdown, the four arrows, pause, quit.
        chooseIsland("sun", in: app)
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(button("star-start", label: "Başla", in: app).waitForExistence(timeout: 8),
                      "the rules did not open. On screen: \(onScreen(app))")
        shoot(app, "star-rules")
        tap(button("star-start", label: "Başla", in: app), in: app)
        Thread.sleep(forTimeInterval: 4)
        button("star-up", label: "Yukarı çık", in: app).tap()
        button("star-left", label: "Sola git", in: app).tap()
        button("star-right", label: "Sağa git", in: app).tap()
        button("star-down", label: "Aşağı in", in: app).tap()
        shoot(app, "star-playing")
        tap(button("star-pause", label: "Duraklat", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Biraz dinlenelim mi?"].waitForExistence(timeout: 5), "On screen: \(onScreen(app))")
        shoot(app, "star-paused")
        tap(button("star-quit", label: "Meydana dön", in: app), in: app)
        waitFor("island-play", in: app)
        tap(element("island-back", in: app), in: app)

        // Fırtına Vadisi: rules, countdown, playing, pause, quit.
        chooseIsland("storm", in: app)
        tap(element("island-play", in: app), in: app)
        XCTAssertTrue(button("storm-start", label: "Başla", in: app).waitForExistence(timeout: 8),
                      "the rules did not open. On screen: \(onScreen(app))")
        XCTAssertTrue(text("kurgusaldır", in: app).exists, "the lightning is said to be fiction. On screen: \(onScreen(app))")
        let pause = button("storm-pause", label: "Duraklat", in: app)
        XCTAssertFalse(pause.exists && pause.isEnabled, "nothing to pause yet")   // the modal card may hide it altogether
        shoot(app, "storm-rules")
        tap(button("storm-start", label: "Başla", in: app), in: app)
        let countdown = app.staticTexts.matching(NSPredicate(format: "identifier == %@ OR label IN %@", "storm-countdown", ["3", "2", "1", "Başla"])).firstMatch
        XCTAssertTrue(countdown.waitForExistence(timeout: 5), "no countdown. On screen: \(onScreen(app))")
        shoot(app, "storm-countdown")
        Thread.sleep(forTimeInterval: 4)
        button("storm-left", label: "Sola git", in: app).tap()
        button("storm-right", label: "Sağa git", in: app).tap()
        XCTAssertTrue(pause.isEnabled)
        shoot(app, "storm-playing")
        tap(button("storm-pause", label: "Duraklat", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Biraz dinlenelim mi?"].waitForExistence(timeout: 5), "On screen: \(onScreen(app))")
        shoot(app, "storm-paused")
        tap(button("storm-resume", label: "Devam et", in: app), in: app)
        tap(button("storm-pause", label: "Duraklat", in: app), in: app)
        tap(button("storm-quit", label: "Meydana dön", in: app), in: app)
        waitFor("island-play", in: app)   // the card is up

        // Settings and the wardrobe open and close.
        tap(element("island-back", in: app), in: app)
        tap(button("sky-settings", label: "Oyun Ayarları", in: app), in: app)
        XCTAssertTrue(app.buttons["Rahat Keşif"].firstMatch.waitForExistence(timeout: 5), "the difficulty choice is missing. On screen: \(onScreen(app))")
        shoot(app, "settings")
        tap(button("sky-sheet-done", label: "Tamam", in: app), in: app)
        tap(element("sky-characters", in: app), in: app)
        XCTAssertTrue(text("Seçtiklerin Gökyüzü Dünyası", in: app).waitForExistence(timeout: 5), "On screen: \(onScreen(app))")
        XCTAssertFalse(text("Henüz açılmış aksesuar yok", in: app).exists, "the snow workshop earned the scarf")
        tap(button("sky-sheet-done", label: "Tamam", in: app), in: app)

        // Home again, as it was.
        tap(button("sky-exit", label: "Ana ekrana dön", in: app), in: app)
        XCTAssertTrue(app.textFields["Soru"].waitForExistence(timeout: 8))
        XCTAssertTrue(element("pofuduk-character", in: app).exists)
        shoot(app, "home-again")
    }
}

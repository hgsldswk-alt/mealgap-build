import XCTest

final class FlowUITests: XCTestCase {
    private let app = XCUIApplication()

    func testAAAWarmUpSimulator() {
        XCTExpectFailure("云端模拟器首次启动可能超时", strict: false)
        app.launchArguments = ["-ui-testing", "-reset", "-skip-first-paywall"]
        app.launch()
        app.terminate()
    }

    override func setUpWithError() throws { continueAfterFailure = false }

    private func launch(_ extra: [String] = [], language: String = "zh-Hans", reset: Bool = true,
                        showWelcome: Bool = false, environment: [String: String] = [:]) {
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : language == "zh-Hant" ? "zh_TW" : language == "ja" ? "ja_JP" : "zh_CN"]
            + (reset ? ["-reset"] : []) + (showWelcome ? [] : ["-skip-first-paywall"]) + extra
        app.launchEnvironment = environment
        app.launch()
    }

    private func button(_ id: String) -> XCUIElement { app.buttons.matching(identifier: id).firstMatch }

    private func tap(_ id: String) {
        tap(app.descendants(matching: .any).matching(identifier: id).firstMatch, named: id)
    }

    private func tap(_ element: XCUIElement, named label: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 6), label)
        if !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, label)
        element.tap()
    }

    private func elements(withIdentifierPrefix prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    private var historyRecords: XCUIElementQuery { elements(withIdentifierPrefix: "history.record.") }
    private var previewTitle: XCUIElement { app.staticTexts.matching(identifier: "preview.title").element }

    func testOneTapStartUndoRestartEndUndo() {
        launch()
        tap("home.start")
        XCTAssertTrue(button("home.finish").waitForExistence(timeout: 5))
        tap("home.undo")
        tap("home.start")
        XCTAssertTrue(button("home.finish").waitForExistence(timeout: 5))
        app.terminate()
        launch(reset: false)
        tap("home.finish")
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        tap("home.undo")
        XCTAssertTrue(button("home.finish").waitForExistence(timeout: 5))
    }

    func testAdjustmentCanBackfillAnEnd() {
        launch(["-fixtures", "-running"])
        tap("home.adjust")
        tap("editor.mode.finish")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "editor.endDate").firstMatch.waitForExistence(timeout: 5))
        tap("editor.save")
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        tap("home.history")
        XCTAssertTrue(historyRecords.firstMatch.waitForExistence(timeout: 5))
    }

    func testCrossMidnightBackfillAndExistingHistory() {
        launch(["-fixtures", "-purchased"], environment: ["MEAL_GAP_TEST_START": "2026-11-13T22:30:00Z", "MEAL_GAP_TEST_END": "2026-11-14T02:05:00Z", "MEAL_GAP_TEST_ZONE": "UTC"])
        tap("home.backfill")
        tap("editor.mode.complete")
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "editor.endDate").firstMatch.waitForExistence(timeout: 5))
        tap("editor.save")
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        tap("home.history")
        XCTAssertTrue(app.staticTexts["11 小时 55 分"].waitForExistence(timeout: 5))
        for _ in 0..<3 where !app.staticTexts["3 小时 35 分"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["3 小时 35 分"].isHittable)
    }

    func testExpiredHistoryOneUsePerFeatureAndPaywall() {
        launch(["-fixtures", "-expired", "-paywall"])
        tap("pro.close")
        waitUntilGone(button("pro.close"))
        tap("home.history")
        tap("history.csv")
        tapPreviewAction("preview.cancel")
        waitUntilGone(previewTitle)
        XCTAssertFalse(app.staticTexts["history.exportReady"].exists)
        tap("history.csv")
        confirmPreview("csv")
        XCTAssertTrue(app.staticTexts["history.exportReady"].waitForExistence(timeout: 5))
        tap("history.csv")
        assertPaywallWithoutPreview()
        tap("pro.close")
        waitUntilGone(button("pro.close"))
        tap("history.trend")
        confirmPreview("trends")
        tap("trend.close")
        waitUntilGone(button("trend.close"))
        tap("history.trend")
        assertPaywallWithoutPreview()
        tap("pro.close")
        waitUntilGone(button("pro.close"))
        tap(historyRecords.firstMatch, named: "history record")
        tap("editor.save")
        XCTAssertTrue(button("history.csv").waitForExistence(timeout: 5))
        app.terminate()
        launch(["-fixtures", "-expired"], reset: false)
        tap("home.history")
        tap("history.csv")
        assertPaywallWithoutPreview()
    }

    func testFirstLaunchOfferCanBeDismissedAndAppearsOnlyOnce() {
        launch(showWelcome: true)
        XCTAssertTrue(button("pro.close").waitForExistence(timeout: 5))
        XCTAssertFalse(button("home.start").exists)
        tap("pro.close")
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        app.terminate()
        launch(reset: false, showWelcome: true)
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        XCTAssertFalse(button("pro.close").exists)
    }

    func testLegacyAndPurchasedUsersSkipFirstLaunchOffer() {
        launch(["-legacy"], showWelcome: true)
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        XCTAssertFalse(button("pro.close").exists)
        tap("home.settings")
        tap("settings.pro")
        let remaining = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "高级功能还剩")).firstMatch
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        app.terminate()
        launch(["-purchased"], showWelcome: true)
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        XCTAssertFalse(button("pro.close").exists)
    }

    func testSixthRecordOpensPaywallWithoutPreview() {
        launch(["-fixtures", "-grandfathered"])
        tap("home.start")
        assertPaywallWithoutPreview()
        tap("pro.close")
        waitUntilGone(button("pro.close"))
        tap("home.history")
        tap(historyRecords.firstMatch, named: "history record")
        tap("editor.save")
        XCTAssertTrue(button("history.csv").waitForExistence(timeout: 5))
    }

    private func confirmPreview(_ feature: String) {
        tapPreviewAction("preview.\(feature).use")
    }

    private func tapPreviewAction(_ id: String) {
        XCTAssertTrue(previewTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(previewTitle.label, "高级功能可免费体验 1 次")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let buttons = app.buttons.matching(identifier: id)
        let action = buttons.element
        XCTAssertTrue(action.waitForExistence(timeout: 5), id)
        XCTAssertEqual(buttons.count, 1, id)
        XCTAssertTrue(action.isHittable, id)
        action.tap()
    }

    private func assertPaywallWithoutPreview() {
        XCTAssertTrue(button("pro.close").waitForExistence(timeout: 5))
        XCTAssertFalse(previewTitle.exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    private func waitUntilGone(_ element: XCUIElement) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed)
    }

    func testDeniedNotificationsLeaveTimingAvailable() {
        launch(["-notifications-denied"])
        tap("home.settings")
        XCTAssertTrue(app.staticTexts["settings.denied"].waitForExistence(timeout: 5))
        tap("settings.close")
        tap("home.start")
        tap("home.finish")
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
    }

    func testCodeAndFileImport() {
        launch(["-expired"], environment: [
            "MEAL_GAP_TEST_CODE": "Template\nMI1:eyJ2ZXJzaW9uIjoxLCJ0YXJnZXRNaW51dGVzIjo3MjB9",
            "MEAL_GAP_TEST_FILE": "{\"version\":1,\n\"targetMinutes\":360}",
        ])
        tap("home.importTemplate")
        tap("import.paste")
        XCTAssertTrue(app.staticTexts["import.preview"].waitForExistence(timeout: 5))
        tap("import.save")
        XCTAssertTrue(app.staticTexts["import.saved"].waitForExistence(timeout: 5))
        tap("import.close")
        tap("home.importTemplateFile")
        XCTAssertTrue(app.staticTexts["import.preview"].waitForExistence(timeout: 5))
        tap("import.save")
        XCTAssertTrue(app.staticTexts["import.saved"].waitForExistence(timeout: 5))
    }

    func testShareTemplateFromHome() {
        launch(["-fixtures"])
        tap("home.shareTemplate")
        tap(elements(withIdentifierPrefix: "home.shareTemplate.option.").firstMatch, named: "template menu option")
        XCTAssertTrue(app.images["share.card"].waitForExistence(timeout: 15))
        tap("share.image")
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: 15))
    }

    func testMilestoneAfterCompletionNotAfterUndoAndRedo() {
        launch(["-fixtures", "-running", "-milestone"])
        tap("home.finish")
        XCTAssertTrue(button("milestone.share").waitForExistence(timeout: 5))
        tap("home.undo")
        tap("home.finish")
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        XCTAssertFalse(button("milestone.share").exists)
    }

    func testLargeTextKeepsPrimaryActionReachable() {
        launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], language: "en")
        tap("home.start")
        XCTAssertTrue(button("home.finish").waitForExistence(timeout: 5))
    }

    func testReviewDemo() {
        launch(language: "en", showWelcome: true)
        tap("pro.close")
        sleep(3)
        tap("home.start"); sleep(3)
        tap("home.finish"); sleep(3)
        tap("home.history"); sleep(3)
        tap("history.close"); sleep(2)
        if app.buttons["milestone.dismiss"].waitForExistence(timeout: 2) { tap("milestone.dismiss"); sleep(1) }
        tap("home.settings"); sleep(2)
        tap("settings.pro"); sleep(4)
        tap("pro.close"); sleep(2)
    }

    func testStoreSimplifiedChinese() { captureStore(language: "zh-Hans") }
    func testStoreTraditionalChinese() { captureStore(language: "zh-Hant") }
    func testStoreEnglish() { captureStore(language: "en") }
    func testStoreJapanese() { captureStore(language: "ja") }

    private func captureStore(language: String) {
        launch(["-fixtures", "-purchased"], language: language)
        XCTAssertTrue(button("home.start").waitForExistence(timeout: 5))
        capture("store-\(language)-01-home")
        app.terminate()
        launch(["-fixtures", "-running", "-purchased"], language: language)
        XCTAssertTrue(app.staticTexts["home.elapsed"].waitForExistence(timeout: 5))
        capture("store-\(language)-02-timer")
        tap("home.history")
        XCTAssertTrue(historyRecords.firstMatch.waitForExistence(timeout: 5))
        capture("store-\(language)-03-history")
        tap("history.trend")
        XCTAssertTrue(button("trend.close").waitForExistence(timeout: 5))
        capture("store-\(language)-04-trends")
        tap("trend.close")
        tap("history.close")
        tap("home.settings")
        tap("settings.templates")
        tap(elements(withIdentifierPrefix: "templates.share.").firstMatch, named: "share template")
        XCTAssertTrue(app.images["share.card"].waitForExistence(timeout: 5))
        capture("store-\(language)-05-template")
        tap("share.image")
        if !app.staticTexts["share.requested"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: 5))
    }

    func testPaidScreenshot() {
        launch(["-fixtures", "-paid-mode", "-paywall", "-expired"])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "pro.testPrice").firstMatch.waitForExistence(timeout: 5))
        capture("paid-01-paywall")
    }

    private func capture(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let directory = ProcessInfo.processInfo.environment["SHOTS_DIR"], !directory.isEmpty {
            let path = URL(fileURLWithPath: directory)
            try? FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: path.appendingPathComponent("\(name).png"), options: .atomic)
        }
    }
}

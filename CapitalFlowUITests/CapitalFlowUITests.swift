import XCTest

final class CapitalFlowUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }
    @MainActor private func launch(persistent: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [persistent ? "--ui-test-store" : "--demo-screenshot", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Comptes"].waitForExistence(timeout: 15))
        return app
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
    }
    @MainActor private func finishEditing(in app: XCUIApplication) {
        let done = app.buttons["import.finishEditing"]
        if done.waitForExistence(timeout: 2) { done.tap() }
    }
    @MainActor func testExplicitBackAndNativeEdgeSwipe() async throws {
        let app = launch()
        app.tabBars.buttons["Comptes"].tap()
        app.staticTexts["Compte courant"].firstMatch.tap()
        let back = app.buttons["navigation.back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5)); back.tap()
        XCTAssertTrue(app.navigationBars["Comptes"].waitForExistence(timeout: 5))
        app.staticTexts["Compte courant"].firstMatch.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue(app.navigationBars["Comptes"].waitForExistence(timeout: 5))
    }
    @MainActor func testImportFilePickerCanBeOpenedAndCancelled() async throws {
        let app = launch()
        app.tabBars.buttons["Dépenses"].tap(); app.buttons["Importer"].tap()
        let choose = app.buttons["import.chooseFile"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5)); XCTAssertTrue(choose.isEnabled); choose.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "Annuler"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.lifetime = .keepAlways; add(attachment)
        cancel.tap(); XCTAssertTrue(choose.waitForExistence(timeout: 5))
    }
    @MainActor func testLocalRulesProducePreviewWithoutSaving() async throws {
        let app = launch()
        app.tabBars.buttons["Dépenses"].tap(); app.buttons["Importer"].tap()
        let source = app.textViews["import.source"]
        reveal(source, in: app); source.tap(); source.typeText("01/11/2026 Magasin -42,50")
        finishEditing(in: app)
        let rules = app.buttons["Utiliser seulement les règles locales"]
        reveal(rules, in: app); rules.tap()
        let merchant = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Magasin")).firstMatch
        reveal(merchant, in: app); XCTAssertTrue(merchant.waitForExistence(timeout: 5))
        let validate = app.buttons["import.validate"]
        reveal(validate, in: app); XCTAssertTrue(validate.exists); XCTAssertFalse(validate.isEnabled)
    }
    @MainActor func testAppleIntelligenceSetupIsAccessibleAndCanReturn() async throws {
        let app = launch()
        app.buttons["Réglages"].firstMatch.tap()
        let setup = app.buttons["settings.appleIntelligence"]
        reveal(setup, in: app); XCTAssertTrue(setup.exists); setup.tap()
        XCTAssertTrue(app.buttons["ai.refresh"].waitForExistence(timeout: 5))
        app.buttons["ai.refresh"].tap()
        app.buttons["navigation.back"].tap()
        XCTAssertTrue(app.navigationBars["Réglages"].waitForExistence(timeout: 5))
    }
    @MainActor func testDeepSeekRequiresKeyAndOpensItsConfiguration() async throws {
        let app = launch()
        app.tabBars.buttons["Dépenses"].tap(); app.buttons["Importer"].tap()
        let source = app.textViews["import.source"]
        reveal(source, in: app); source.tap(); source.typeText("01/11/2026 Magasin -42,50")
        finishEditing(in: app)
        let picker = app.buttons["import.engine"]
        reveal(picker, in: app); picker.tap(); app.buttons["DeepSeek"].tap()
        let extract = app.buttons["import.extract"]
        reveal(extract, in: app); extract.tap()
        XCTAssertFalse(app.buttons["import.authorizeExternal"].exists)
        let configure = app.buttons["Configurer la clé API et le modèle"]
        reveal(configure, in: app); configure.tap()
        let key = app.secureTextFields["Clé API (Keychain)"]
        reveal(key, in: app); XCTAssertTrue(key.exists)
        XCTAssertEqual(app.textFields["Identifiant du modèle"].value as? String, "deepseek-flash")
    }
    @MainActor func testSaveImportStaysOpenAndRemembersCategoryAfterRelaunch() async throws {
        let app = launch(persistent: true)
        let formatter = DateFormatter(); formatter.dateFormat = "dd/MM/yyyy"
        let date = formatter.string(from: Date()), unique = UUID().uuidString.prefix(6)
        app.tabBars.buttons["Dépenses"].tap(); app.buttons["Importer"].tap()
        let source = app.textViews["import.source"]
        reveal(source, in: app); source.tap(); source.typeText("date;libelle;montant;categorie\n\(date);CB CARREFOUR PARIS \(unique);-42,50;Courses\n\(date);ALIEXPRESS \(unique);-15,00;Shopping")
        finishEditing(in: app)
        let csv = app.switches["import.csv"]; reveal(csv, in: app); csv.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(csv.value as? String, "1")
        let rules = app.buttons["Utiliser seulement les règles locales"]; reveal(rules, in: app); rules.tap()
        let reviewed = app.switches["import.reviewed"]; reveal(reviewed, in: app)
        reviewed.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(reviewed.value as? String, "1")
        let validate = app.buttons["import.validate"]; reveal(validate, in: app); XCTAssertTrue(validate.isEnabled); validate.tap()
        XCTAssertTrue(app.alerts["Dépenses enregistrées"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.state, .runningForeground)
        app.alerts.buttons["Continuer"].tap()
        XCTAssertTrue(app.navigationBars["Importer et vérifier"].exists)
        app.terminate(); app.launch()
        XCTAssertTrue(app.tabBars.buttons["Dépenses"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Dépenses"].tap(); app.buttons["Importer"].tap()
        let next = app.textViews["import.source"]; reveal(next, in: app); next.tap(); next.typeText("\(date) CB CARREFOUR LYON \(unique) -17,50")
        finishEditing(in: app)
        let nextRules = app.buttons["Utiliser seulement les règles locales"]; reveal(nextRules, in: app); nextRules.tap()
        let memory = app.staticTexts["Catégorie mémorisée : Courses"]; reveal(memory, in: app); XCTAssertTrue(memory.exists)
    }
}

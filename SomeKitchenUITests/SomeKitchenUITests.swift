import XCTest

@MainActor
final class SomeKitchenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCreateRecipeAndPersistAcrossRelaunch() throws {
        let storeName = "RecipePersist-\(UUID().uuidString)"

        let app = XCUIApplication()
        app.launchArguments = ["--uitesting-store-name", storeName]
        app.launch()

        let addButton = app.buttons["recipes.addButton"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 5))
        addButton.tap()

        let nameField = app.textFields["recipeEditor.nameField"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("肉じゃがテスト")

        let saveButton = app.buttons["recipeEditor.saveButton"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()

        XCTAssertTrue(app.staticTexts["肉じゃがテスト"].waitForExistence(timeout: 5))

        // Relaunch against the same disk store to verify persistence (T01).
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["--uitesting-store-name", storeName]
        relaunched.launch()

        XCTAssertTrue(relaunched.staticTexts["肉じゃがテスト"].waitForExistence(timeout: 5))
    }

    func testMenuToShoppingAndManualItemPersistence() throws {
        let storeName = "ShoppingPersist-\(UUID().uuidString)"

        let app = XCUIApplication()
        app.launchArguments = ["--uitesting-store-name", storeName, "--seed-sample-data"]
        app.launch()

        let menuTab = app.tabBars.buttons["メニュー"]
        XCTAssertTrue(menuTab.waitForExistence(timeout: 5))
        menuTab.tap()

        let generateButton = app.buttons["menuPlan.generateShoppingButton"]
        XCTAssertTrue(generateButton.waitForExistence(timeout: 5))
        generateButton.tap()

        let addManualButton = app.buttons["shopping.addManualButton"]
        XCTAssertTrue(addManualButton.waitForExistence(timeout: 5))
        addManualButton.tap()

        let manualName = app.textFields["manualItem.nameField"]
        XCTAssertTrue(manualName.waitForExistence(timeout: 5))
        manualName.tap()
        manualName.typeText("弁当容器")

        let manualSave = app.buttons["manualItem.saveButton"]
        XCTAssertTrue(manualSave.waitForExistence(timeout: 5))
        manualSave.tap()

        let bentoPredicate = NSPredicate(format: "label CONTAINS %@", "弁当容器")
        var bentoButton = app.buttons.matching(bentoPredicate).firstMatch
        for _ in 0..<5 where !bentoButton.exists {
            app.swipeUp()
            bentoButton = app.buttons.matching(bentoPredicate).firstMatch
        }
        XCTAssertTrue(bentoButton.waitForExistence(timeout: 5))
        // Toggle checked state so we also verify checked persistence across relaunch (T08).
        bentoButton.tap()

        // Relaunch and confirm shopping list + manual item + checked state survived (T08).
        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["--uitesting-store-name", storeName, "--initial-tab", "shopping"]
        relaunched.launch()

        let completedToggle = relaunched.buttons["shopping.completedSectionToggle"]
        for _ in 0..<6 where !completedToggle.exists {
            relaunched.swipeUp()
        }
        XCTAssertTrue(completedToggle.waitForExistence(timeout: 5))
        completedToggle.tap()

        var persistedBento = relaunched.buttons.matching(bentoPredicate).firstMatch
        for _ in 0..<4 where !persistedBento.exists {
            relaunched.swipeUp()
            persistedBento = relaunched.buttons.matching(bentoPredicate).firstMatch
        }
        XCTAssertTrue(persistedBento.waitForExistence(timeout: 5))
        XCTAssertEqual(persistedBento.value as? String, "購入済み")
    }

    func testSettingsAndBackupNavigation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--uitesting", "--seed-sample-data"]
        app.launch()

        let settingsButton = app.buttons["toolbar.settingsButton"]
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()

        let backupLink = app.buttons["settings.backupLink"]
        XCTAssertTrue(backupLink.waitForExistence(timeout: 5))
        backupLink.tap()

        XCTAssertTrue(app.buttons["backup.exportButton"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["backup.importButton"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()

        let closeButton = app.buttons["settings.closeButton"]
        XCTAssertTrue(closeButton.waitForExistence(timeout: 5))
        closeButton.tap()
    }

    func testDarkModeAndAccessibilityDynamicTypeSmoke() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--uitesting",
            "--seed-sample-data",
            "--force-dark",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityExtraLarge"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["recipes.addButton"].waitForExistence(timeout: 5))

        app.tabBars.buttons["メニュー"].tap()
        XCTAssertTrue(app.buttons["menuPlan.generateShoppingButton"].waitForExistence(timeout: 5))
        app.buttons["menuPlan.generateShoppingButton"].tap()

        XCTAssertTrue(app.buttons["shopping.addManualButton"].waitForExistence(timeout: 5))
    }
}

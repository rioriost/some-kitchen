import Foundation
import SwiftData
import Testing
@testable import SomeKitchen

private enum PersistenceTestHelper {
    static func makeTemporaryStoreURL(prefix: String) -> (directory: URL, storeURL: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SomeKitchen-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        let storeURL = directory.appendingPathComponent("SomeKitchen.sqlite")
        return (directory, storeURL)
    }

    @MainActor
    static func seedRecipe(
        repository: KitchenRepository,
        name: String,
        categoryID: UUID? = nil,
        baseQuantity: Decimal,
        baseUnit: RecipeBaseUnit,
        ingredients: [RecipeIngredientDraft],
        steps: [String] = ["下ごしらえをする", "仕上げる"],
        photoID: UUID? = nil
    ) throws -> RecipeEntity {
        try repository.saveRecipe(
            draft: RecipeDraft(
                name: name,
                categoryID: categoryID,
                baseQuantity: baseQuantity,
                baseUnit: baseUnit,
                notes: "テスト用メモ",
                photoID: photoID,
                ingredients: ingredients,
                steps: steps.map { RecipeStepDraft(text: $0) }
            )
        )
    }
}

@Suite("DataPersistence Core (T01, T02, T17)")
@MainActor
struct DataPersistenceCoreTests {
    @Test("T01: Disk persistence survives container reopen")
    func diskPersistenceAcrossReopen() throws {
        let (directory, storeURL) = PersistenceTestHelper.makeTemporaryStoreURL(prefix: "T01")
        defer { try? FileManager.default.removeItem(at: directory) }

        let savedRecipeID: UUID
        let savedPhotoID = UUID()

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            let repo = KitchenRepository(context: container.mainContext)

            let category = try repo.createCategory(name: "惣菜")
            let supplier = try repo.createSupplier(name: "八百屋")
            let carrot = try repo.createIngredient(
                name: "にんじん",
                aliases: ["人参"],
                defaultUnit: .gram,
                defaultSupplier: supplier,
                purchasePackQuantity: 500,
                purchasePackUnit: .gram
            )
            let salt = try repo.createIngredient(name: "塩", defaultUnit: .gram, isStaple: true)
            _ = try repo.savePhotoAsset(
                StoredPhotoInfo(
                    id: savedPhotoID,
                    relativePath: "Photos/\(savedPhotoID.uuidString).jpg",
                    mediaType: "image/jpeg",
                    byteCount: 1024,
                    checksumSHA256: "abc123"
                )
            )

            let recipe = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "ひじき煮",
                categoryID: category.id,
                baseQuantity: 1,
                baseUnit: .kilogram,
                ingredients: [
                    RecipeIngredientDraft(ingredientID: carrot.id, quantity: 200, unit: .gram, note: "千切り"),
                    RecipeIngredientDraft(
                        ingredientID: salt.id,
                        amountKind: .qualitative,
                        unit: .gram,
                        qualitative: .aLittle
                    )
                ],
                steps: ["にんじんを千切りにする", "調味料で煮含める"],
                photoID: savedPhotoID
            )
            savedRecipeID = recipe.id
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)

        #expect(try repo.fetchCategories().map(\.name) == ["惣菜"])
        #expect(try repo.fetchSuppliers().map(\.name) == ["八百屋"])

        let ingredients = try repo.fetchIngredients()
        let carrot = try #require(ingredients.first { $0.name == "にんじん" })
        #expect(carrot.aliases == ["人参"])
        #expect(carrot.purchasePackQuantity == 500)
        #expect(carrot.purchasePackUnit == .gram)
        #expect(carrot.defaultSupplier?.name == "八百屋")

        let recipe = try #require(try repo.fetchRecipe(id: savedRecipeID))
        #expect(recipe.name == "ひじき煮")
        #expect(recipe.category?.name == "惣菜")
        #expect(recipe.baseQuantity == 1)
        #expect(recipe.baseUnit == .kilogram)
        #expect(recipe.photoID == savedPhotoID)
        #expect(recipe.sortedIngredients.count == 2)
        #expect(recipe.sortedIngredients[0].quantity == 200)
        #expect(recipe.sortedIngredients[1].amountKind == .qualitative)
        #expect(recipe.sortedIngredients[1].qualitative == .aLittle)
        #expect(recipe.sortedSteps.map(\.text) == ["にんじんを千切りにする", "調味料で煮含める"])

        let photoAsset = try #require(repo.fetchPhotoAsset(id: savedPhotoID))
        #expect(photoAsset.checksumSHA256 == "abc123")
        #expect(try repo.referencedPhotoPaths() == ["Photos/\(savedPhotoID.uuidString).jpg"])
    }

    @Test("T02: Weight, serving, and count recipes coexist on the same business day")
    func mixedRecipeUnitsOnSameBusinessDay() throws {
        let (directory, storeURL) = PersistenceTestHelper.makeTemporaryStoreURL(prefix: "T02")
        defer { try? FileManager.default.removeItem(at: directory) }

        let date = try #require(BusinessDate(key: "2026-05-01"))
        let weightRecipeID: UUID

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            let repo = KitchenRepository(context: container.mainContext)

            let carrot = try repo.createIngredient(name: "にんじん", defaultUnit: .gram)
            let chicken = try repo.createIngredient(name: "鶏もも肉", defaultUnit: .gram)
            let egg = try repo.createIngredient(name: "卵", defaultUnit: .piece)

            let weightRecipe = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "ひじき煮",
                baseQuantity: 1,
                baseUnit: .kilogram,
                ingredients: [RecipeIngredientDraft(ingredientID: carrot.id, quantity: 200, unit: .gram)]
            )
            let servingRecipe = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "鶏の唐揚げ弁当",
                baseQuantity: 10,
                baseUnit: .serving,
                ingredients: [RecipeIngredientDraft(ingredientID: chicken.id, quantity: 1000, unit: .gram)]
            )
            let countRecipe = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "だし巻き玉子",
                baseQuantity: 5,
                baseUnit: .stick,
                ingredients: [RecipeIngredientDraft(ingredientID: egg.id, quantity: 15, unit: .piece)]
            )
            weightRecipeID = weightRecipe.id

            let plan = try repo.fetchOrCreateMenuPlan(for: date)
            let weightRow = try repo.addRecipe(weightRecipe, to: plan, targetQuantity: Decimal(string: "1.5"), targetUnit: .kilogram)
            _ = try repo.addRecipe(servingRecipe, to: plan, targetQuantity: 25, targetUnit: .serving)
            _ = try repo.addRecipe(countRecipe, to: plan, targetQuantity: 8, targetUnit: .stick)

            // Compatible unit increment: +500g into existing 1.5kg row -> 2.0kg
            let incremented = try repo.addRecipe(
                weightRecipe,
                to: plan,
                targetQuantity: 500,
                targetUnit: .gram,
                duplicateMode: .incrementExisting
            )
            #expect(incremented.id == weightRow.id)
            #expect(incremented.targetQuantity == 2)
            #expect(incremented.targetUnit == .kilogram)

            // Separate row mode adds a distinct entry
            let separate = try repo.addRecipe(
                weightRecipe,
                to: plan,
                targetQuantity: Decimal(string: "0.5"),
                targetUnit: .kilogram,
                duplicateMode: .separateRow
            )
            #expect(separate.id != weightRow.id)

            // Incompatible unit update must be rejected
            #expect(throws: RepositoryError.validationFailed(.incompatibleMenuUnit(recipeBaseUnit: .kilogram, targetUnit: .serving))) {
                try repo.updateMenuItem(weightRow, targetQuantity: 3, targetUnit: .serving)
            }
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)
        let persistedPlan = try #require(repo.fetchMenuPlan(for: date))
        let items = persistedPlan.sortedItems

        #expect(items.count == 4)
        #expect(items[0].recipeID == weightRecipeID)
        #expect(items[0].targetQuantity == 2)
        #expect(items[0].targetUnit == .kilogram)
        #expect(items[1].targetQuantity == 25)
        #expect(items[1].targetUnit == .serving)
        #expect(items[2].targetQuantity == 8)
        #expect(items[2].targetUnit == .stick)
        #expect(items[3].targetQuantity == Decimal(string: "0.5"))
    }

    @Test("T17: BusinessDate key lookup is timezone-independent")
    func businessDatePersistenceTimezoneIndependent() throws {
        let (directory, storeURL) = PersistenceTestHelper.makeTemporaryStoreURL(prefix: "T17")
        defer { try? FileManager.default.removeItem(at: directory) }

        let targetDate = try #require(BusinessDate(key: "2026-07-15"))

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            let repo = KitchenRepository(context: container.mainContext)
            let plan = try repo.fetchOrCreateMenuPlan(for: targetDate)
            #expect(plan.businessDateKey == "2026-07-15")
            #expect(plan.businessDate == targetDate)
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)

        let tokyoTZ = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let utcTZ = try #require(TimeZone(identifier: "UTC"))
        let laTZ = try #require(TimeZone(identifier: "America/Los_Angeles"))

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = utcTZ
        let noonUTC = try #require(
            utcCalendar.date(from: DateComponents(year: 2026, month: 7, day: 15, hour: 12))
        )

        #expect(repo.fetchMenuPlan(for: BusinessDate.from(date: noonUTC, timeZone: tokyoTZ))?.businessDateKey == "2026-07-15")
        #expect(repo.fetchMenuPlan(for: BusinessDate.from(date: noonUTC, timeZone: utcTZ))?.businessDateKey == "2026-07-15")
        #expect(repo.fetchMenuPlan(for: BusinessDate.from(date: noonUTC, timeZone: laTZ))?.businessDateKey == "2026-07-15")
        #expect(repo.fetchMenuPlan(for: try #require(BusinessDate(key: "2026-07-14"))) == nil)
        #expect(repo.fetchMenuPlan(for: try #require(BusinessDate(key: "2026-07-16"))) == nil)
    }

    @Test("Ingredient delete refusal, merge repointing, and JapaneseNormalizer search")
    func ingredientDeleteRefusalMergeAndSearch() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let repo = KitchenRepository(context: container.mainContext)
        let shoppingService = ShoppingListService(context: container.mainContext)

        let supplier = try repo.createSupplier(name: "八百屋")
        let source = try repo.createIngredient(name: "人参", aliases: ["キャロット"], defaultUnit: .gram)
        let target = try repo.createIngredient(
            name: "にんじん",
            aliases: ["ニンジン"],
            defaultUnit: .gram,
            defaultSupplier: supplier
        )

        #expect(try repo.searchIngredients(query: "ﾆﾝｼﾞﾝ").map(\.id).contains(target.id))
        #expect(try repo.searchIngredients(query: "きゃろっと").map(\.id) == [source.id])

        let recipe = try PersistenceTestHelper.seedRecipe(
            repository: repo,
            name: "きんぴら",
            baseQuantity: 1,
            baseUnit: .kilogram,
            ingredients: [RecipeIngredientDraft(ingredientID: source.id, quantity: 300, unit: .gram)]
        )
        let plan = try repo.fetchOrCreateMenuPlan(for: try #require(BusinessDate(key: "2026-06-10")))
        _ = try repo.addRecipe(recipe, to: plan)
        let (list, _) = try shoppingService.generateOrFetchList(for: plan, defaultExcludeStaples: false)

        #expect(throws: RepositoryError.ingredientInUse(recipeNames: ["きんぴら"])) {
            try repo.deleteIngredient(source)
        }
        #expect(throws: RepositoryError.cannotMergeSameIngredient) {
            try repo.mergeIngredient(source, into: source)
        }

        try repo.mergeIngredient(source, into: target)

        let remainingIngredients = try repo.fetchIngredients()
        #expect(remainingIngredients.count == 1)
        #expect(remainingIngredients[0].id == target.id)
        #expect(Set(remainingIngredients[0].aliases) == Set(["ニンジン", "人参", "キャロット"]))
        #expect(recipe.sortedIngredients[0].ingredient?.id == target.id)
        #expect(list.sortedItems[0].ingredientID == target.id)
    }

    @Test("Menu templates (R10), recipe duplicate/archive, and SampleDataSeeder")
    func menuTemplatesRecipeLifecycleAndSeeder() throws {
        let container = try ModelContainerFactory.makeInMemoryContainer()
        let repo = KitchenRepository(context: container.mainContext)
        let today = try #require(BusinessDate(key: "2026-08-01"))
        let tomorrow = try #require(BusinessDate(key: "2026-08-02"))

        #expect(try SampleDataSeeder.seedIfEmpty(context: container.mainContext, referenceDate: today))
        #expect(try SampleDataSeeder.seedIfEmpty(context: container.mainContext, referenceDate: today) == false)

        let recipes = try repo.fetchRecipes(sortOrder: .nameAscending)
        #expect(recipes.count == 5)

        let todayPlan = try #require(repo.fetchMenuPlan(for: today))
        #expect(todayPlan.sortedItems.count == 3)

        let template = try repo.saveMenuTemplate(name: "定番メニュー", from: todayPlan)
        #expect(try repo.fetchMenuTemplates().map(\.name) == ["定番メニュー"])

        let tomorrowPlan = try repo.fetchOrCreateMenuPlan(for: tomorrow)
        let appliedCount = try repo.applyMenuTemplate(template, to: tomorrowPlan)
        #expect(appliedCount == 3)
        #expect(tomorrowPlan.sortedItems.count == 3)

        try repo.deleteMenuTemplate(template)
        #expect(try repo.fetchMenuTemplates().isEmpty)

        let original = try #require(recipes.first)
        let duplicated = try repo.duplicateRecipe(original)
        #expect(duplicated.name == "\(original.name)（コピー）")
        #expect(duplicated.sortedIngredients.count == original.sortedIngredients.count)

        try repo.archiveRecipe(duplicated)
        #expect(duplicated.isArchived)
        #expect(try repo.fetchRecipes(includeArchived: false).contains { $0.id == duplicated.id } == false)
        #expect(try repo.fetchRecipes(includeArchived: true).contains { $0.id == duplicated.id })

        try repo.unarchiveRecipe(duplicated)
        #expect(duplicated.isArchived == false)
    }
}

@Suite("ShoppingList Persistence & Recalculation (T08, T09, T10)")
@MainActor
struct ShoppingListPersistenceTests {
    @Test("T08: Checked state and manual items persist across reopen")
    func checkedStateAndManualItemsPersistAcrossReopen() throws {
        let (directory, storeURL) = PersistenceTestHelper.makeTemporaryStoreURL(prefix: "T08")
        defer { try? FileManager.default.removeItem(at: directory) }

        let date = try #require(BusinessDate(key: "2026-05-10"))
        let carrotItemID: UUID
        let manualItemID: UUID

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            let repo = KitchenRepository(context: container.mainContext)
            let service = ShoppingListService(context: container.mainContext)

            let wholesale = try repo.createSupplier(name: "業務用食材店")
            let carrot = try repo.createIngredient(name: "にんじん", defaultUnit: .gram)
            let soySauce = try repo.createIngredient(name: "醤油", defaultUnit: .milliliter, isStaple: true)
            let recipe = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "ひじき煮",
                baseQuantity: 1,
                baseUnit: .kilogram,
                ingredients: [
                    RecipeIngredientDraft(ingredientID: carrot.id, quantity: 200, unit: .gram),
                    RecipeIngredientDraft(ingredientID: soySauce.id, quantity: 50, unit: .milliliter)
                ]
            )

            let plan = try repo.fetchOrCreateMenuPlan(for: date)
            _ = try repo.addRecipe(recipe, to: plan)
            let (list, emptyNames) = try service.generateOrFetchList(for: plan, defaultExcludeStaples: true)
            #expect(emptyNames.isEmpty)

            let carrotRow = try #require(list.sortedItems.first { $0.nameSnapshot == "にんじん" })
            let soyRow = try #require(list.sortedItems.first { $0.nameSnapshot == "醤油" })
            #expect(soyRow.excludedAsStaple)

            try service.toggleCheck(item: carrotRow)
            #expect(carrotRow.checked)
            #expect(carrotRow.purchasedQuantity == 200)
            #expect(carrotRow.lastCheckedIncrement == 200)

            let manual = try service.addManualItem(
                to: list,
                name: "割り箸",
                quantity: 2,
                unit: .bag,
                supplier: wholesale,
                notes: "予備"
            )
            #expect(throws: RepositoryError.cannotDeleteNonManualShoppingItem) {
                try service.deleteManualItem(carrotRow)
            }

            carrotItemID = carrotRow.id
            manualItemID = manual.id
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)
        let service = ShoppingListService(context: reopened.mainContext)

        let plan = try #require(repo.fetchMenuPlan(for: date))
        let list = try #require(plan.activeShoppingList)

        let carrotRow = try #require(list.sortedItems.first { $0.id == carrotItemID })
        #expect(carrotRow.checked)
        #expect(carrotRow.purchasedQuantity == 200)
        #expect(carrotRow.lastCheckedIncrement == 200)

        let manualRow = try #require(list.sortedItems.first { $0.id == manualItemID })
        #expect(manualRow.sourceKind == .manual)
        #expect(manualRow.nameSnapshot == "割り箸")
        #expect(manualRow.requiredQuantity == 2)
        #expect(manualRow.baseUnit == .bag)
        #expect(manualRow.supplier?.name == "業務用食材店")
        #expect(manualRow.notes == "予備")

        try service.toggleCheck(item: carrotRow)
        #expect(carrotRow.checked == false)
        #expect(carrotRow.purchasedQuantity == .zero)

        try service.deleteManualItem(manualRow)
        #expect(list.sortedItems.contains { $0.id == manualItemID } == false)
    }

    @Test("T09: Recalculation detects increased requirement, unchecks, and surfaces additional shortage")
    func recalculationDetectsIncreaseUnchecksAndSurfacesShortage() throws {
        let (directory, storeURL) = PersistenceTestHelper.makeTemporaryStoreURL(prefix: "T09")
        defer { try? FileManager.default.removeItem(at: directory) }

        let date = try #require(BusinessDate(key: "2026-05-12"))

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            let repo = KitchenRepository(context: container.mainContext)
            let service = ShoppingListService(context: container.mainContext)

            let carrot = try repo.createIngredient(name: "にんじん", defaultUnit: .gram)
            let burdock = try repo.createIngredient(name: "ごぼう", defaultUnit: .gram)
            let egg = try repo.createIngredient(name: "卵", defaultUnit: .piece)

            let nimono = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "根菜の煮物",
                baseQuantity: 1,
                baseUnit: .kilogram,
                ingredients: [
                    RecipeIngredientDraft(ingredientID: carrot.id, quantity: 300, unit: .gram),
                    RecipeIngredientDraft(ingredientID: burdock.id, quantity: 200, unit: .gram)
                ]
            )
            let tamago = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "だし巻き玉子",
                baseQuantity: 5,
                baseUnit: .stick,
                ingredients: [RecipeIngredientDraft(ingredientID: egg.id, quantity: 6, unit: .piece)]
            )

            let plan = try repo.fetchOrCreateMenuPlan(for: date)
            let nimonoItem = try repo.addRecipe(nimono, to: plan, targetQuantity: 1, targetUnit: .kilogram)
            let tamagoItem = try repo.addRecipe(tamago, to: plan, targetQuantity: 5, targetUnit: .stick)

            let (list, _) = try service.generateOrFetchList(for: plan, defaultExcludeStaples: false)
            #expect(try service.needsRecalculation(list: list, plan: plan) == false)

            let carrotRow = try #require(list.sortedItems.first { $0.nameSnapshot == "にんじん" })
            let burdockRow = try #require(list.sortedItems.first { $0.nameSnapshot == "ごぼう" })
            let eggRow = try #require(list.sortedItems.first { $0.nameSnapshot == "卵" })
            try service.toggleCheck(item: carrotRow)
            try service.updateItemAdjustments(
                item: burdockRow,
                onHandQuantity: .zero,
                purchaseOverride: 250,
                supplier: nil,
                excludedAsStaple: false,
                notes: "手動調整"
            )
            try service.toggleCheck(item: eggRow)
            _ = try service.addManualItem(to: list, name: "ラップ", quantity: 1, unit: .stick, supplier: nil, notes: "")

            try repo.updateMenuItem(nimonoItem, targetQuantity: 2, targetUnit: .kilogram)
            try repo.deleteMenuItem(tamagoItem)

            #expect(try service.needsRecalculation(list: list, plan: plan))

            let diff = try service.previewRecalculation(list: list, plan: plan)
            #expect(diff.hasChanges)
            let carrotDiff = try #require(diff.increased.first { $0.name == "にんじん" })
            #expect(carrotDiff.willUncheck)
            #expect(carrotDiff.additionalRemainingBase == 300)
            #expect(diff.needsReview.contains { $0.name == "ごぼう" })
            #expect(diff.retainedPurchased.contains { $0.name == "卵" })

            _ = try service.applyRecalculation(list: list, plan: plan)
            #expect(try service.needsRecalculation(list: list, plan: plan) == false)
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)
        let service = ShoppingListService(context: reopened.mainContext)

        let plan = try #require(repo.fetchMenuPlan(for: date))
        let list = try #require(plan.activeShoppingList)

        let carrotRow = try #require(list.sortedItems.first { $0.nameSnapshot == "にんじん" })
        #expect(carrotRow.checked == false)
        #expect(carrotRow.requiredQuantity == 600)
        #expect(carrotRow.purchasedQuantity == 300)
        #expect(carrotRow.needsReview == false)
        #expect(service.metrics(for: carrotRow).remainingBase == 300)

        let burdockRow = try #require(list.sortedItems.first { $0.nameSnapshot == "ごぼう" })
        #expect(burdockRow.requiredQuantity == 400)
        #expect(burdockRow.purchaseOverride == 250)
        #expect(burdockRow.needsReview)

        let eggRow = try #require(list.sortedItems.first { $0.nameSnapshot == "卵" })
        #expect(eggRow.sourceKind == .retainedPurchased)
        #expect(eggRow.checked)
        #expect(eggRow.purchasedQuantity == 6)
        #expect(eggRow.requiredQuantity == .zero)

        #expect(list.sortedItems.contains { $0.sourceKind == .manual && $0.nameSnapshot == "ラップ" })
    }

    @Test("T10: Supplier grouping and fallback to 未分類 after supplier deletion")
    func supplierGroupingAndUncategorizedAfterDeletion() throws {
        let (directory, storeURL) = PersistenceTestHelper.makeTemporaryStoreURL(prefix: "T10")
        defer { try? FileManager.default.removeItem(at: directory) }

        let date = try #require(BusinessDate(key: "2026-05-15"))

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            let repo = KitchenRepository(context: container.mainContext)
            let service = ShoppingListService(context: container.mainContext)

            let greengrocer = try repo.createSupplier(name: "八百屋")
            let supermarket = try repo.createSupplier(name: "スーパー")

            let carrot = try repo.createIngredient(name: "にんじん", defaultUnit: .gram, defaultSupplier: greengrocer)
            let egg = try repo.createIngredient(name: "卵", defaultUnit: .piece, defaultSupplier: supermarket)

            let recipe = try PersistenceTestHelper.seedRecipe(
                repository: repo,
                name: "玉子炒め",
                baseQuantity: 1,
                baseUnit: .serving,
                ingredients: [
                    RecipeIngredientDraft(ingredientID: carrot.id, quantity: 100, unit: .gram),
                    RecipeIngredientDraft(ingredientID: egg.id, quantity: 2, unit: .piece)
                ]
            )
            let plan = try repo.fetchOrCreateMenuPlan(for: date)
            _ = try repo.addRecipe(recipe, to: plan)
            let (list, _) = try service.generateOrFetchList(for: plan, defaultExcludeStaples: false)

            let beforeShare = service.shareText(for: list)
            #expect(beforeShare.contains("■ 八百屋"))
            #expect(beforeShare.contains("■ スーパー"))

            try repo.deleteSupplier(greengrocer)
            #expect(carrot.defaultSupplier == nil)

            let carrotItem = try #require(list.sortedItems.first { $0.nameSnapshot == "にんじん" })
            #expect(carrotItem.supplier == nil)
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)
        let service = ShoppingListService(context: reopened.mainContext)

        let plan = try #require(repo.fetchMenuPlan(for: date))
        let list = try #require(plan.activeShoppingList)
        let afterShare = service.shareText(for: list)

        #expect(afterShare.contains("■ 八百屋") == false)
        #expect(afterShare.contains("■ スーパー"))
        #expect(afterShare.contains("■ 未分類"))
        #expect(afterShare.contains("にんじん"))
        let superRange = try #require(afterShare.range(of: "■ スーパー"))
        let unclassifiedRange = try #require(afterShare.range(of: "■ 未分類"))
        #expect(superRange.lowerBound < unclassifiedRange.lowerBound)
    }
}

import CoreGraphics
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import SomeKitchen

struct BackupTestSandbox {
    let root: URL
    let storeURL: URL
    let photosDir: URL
    let thumbsDir: URL
    let preRestoreDir: URL
    let container: ModelContainer
    let photoStore: PhotoStore
    let service: AtomicBackupService

    @MainActor
    static func create(label: String) throws -> BackupTestSandbox {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SomeKitchen-\(label)-\(UUID().uuidString)", isDirectory: true)
        let storeURL = root.appendingPathComponent("SomeKitchen.store")
        let photosDir = root.appendingPathComponent("Photos", isDirectory: true)
        let thumbsDir = root.appendingPathComponent("Thumbnails", isDirectory: true)
        let preRestoreDir = root.appendingPathComponent("PreRestoreBackups", isDirectory: true)

        let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let photoStore = PhotoStore(baseDirectory: photosDir, thumbnailDirectory: thumbsDir)
        let service = AtomicBackupService(
            container: container,
            photoStore: photoStore,
            preRestoreDirectory: preRestoreDir,
            appVersion: "1.0.0"
        )

        return BackupTestSandbox(
            root: root,
            storeURL: storeURL,
            photosDir: photosDir,
            thumbsDir: thumbsDir,
            preRestoreDir: preRestoreDir,
            container: container,
            photoStore: photoStore,
            service: service
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: root)
    }
}

struct FullDatasetIDs {
    let categorySimmerID = UUID()
    let categoryGrillID = UUID()
    let supplierProduceID = UUID()
    let supplierFishID = UUID()
    let ingredientPotatoID = UUID()
    let ingredientSoySauceID = UUID()
    let ingredientMackerelID = UUID()
    let photoID = UUID()
    let recipeNikujagaID = UUID()
    let recipeMackerelID = UUID()
    let recipeIngQuantifiedID = UUID()
    let recipeIngQualitativeID = UUID()
    let recipeIngMackerelID = UUID()
    let step1ID = UUID()
    let step2ID = UUID()
    let stepMackerelID = UUID()
    let menuPlanID = UUID()
    let menuItemNikujagaID = UUID()
    let menuItemMackerelID = UUID()
    let menuItemSnapshotOnlyID = UUID()
    let templateID = UUID()
    let templateItemID = UUID()
    let shoppingListID = UUID()
    let shoppingItemPotatoID = UUID()
    let shoppingItemSoyID = UUID()
    let shoppingItemManualID = UUID()
    let shoppingItemRetainedID = UUID()
    let contributionQuantifiedID = UUID()
    let contributionQualitativeID = UUID()
}

enum BackupTestFixtures {
    static let fixedTimestamp = Date(timeIntervalSince1970: 1_764_900_000)

    fileprivate struct InsertedCatalog {
        let catSimmer: CategoryEntity
        let catGrill: CategoryEntity
        let supProduce: SupplierEntity
        let supFish: SupplierEntity
        let ingPotato: IngredientEntity
        let ingSoy: IngredientEntity
        let ingMackerel: IngredientEntity
    }

    static func makeJPEGData(
        width: Int = 320,
        height: Int = 240,
        red: CGFloat = 0.18,
        green: CGFloat = 0.36,
        blue: CGFloat = 0.54
    ) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            throw PhotoStoreError.encodingFailed
        }

        context.setFillColor(red: red, green: green, blue: blue, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        guard let cgImage = context.makeImage() else {
            throw PhotoStoreError.encodingFailed
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PhotoStoreError.encodingFailed
        }

        CGImageDestinationAddImage(
            destination,
            cgImage,
            [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoStoreError.encodingFailed
        }
        return output as Data
    }

    @MainActor
    static func populateFullDataset(
        in sandbox: BackupTestSandbox,
        ids: FullDatasetIDs
    ) async throws -> (photoInfo: StoredPhotoInfo, photoBytes: Data) {
        let rawJPEG = try makeJPEGData(width: 400, height: 300, red: 0.12, green: 0.28, blue: 0.48)
        let storedPhoto = try await sandbox.photoStore.saveImageData(rawJPEG, id: ids.photoID)
        let savedPhotoBytes = try await sandbox.photoStore.loadImageData(relativePath: storedPhoto.relativePath)

        let context = ModelContext(sandbox.container)
        context.autosaveEnabled = false

        let catalog = insertCatalog(in: context, ids: ids, storedPhoto: storedPhoto)
        insertRecipes(in: context, ids: ids, catalog: catalog)
        let menuPlan = insertMenus(in: context, ids: ids)
        insertShopping(in: context, ids: ids, menuPlan: menuPlan, catalog: catalog)

        try context.save()
        return (storedPhoto, savedPhotoBytes)
    }

    @MainActor
    static func verifyFullDataset(
        in context: ModelContext,
        ids: FullDatasetIDs,
        storedPhoto: StoredPhotoInfo
    ) throws {
        try verifyCatalogAndRecipes(in: context, ids: ids, storedPhoto: storedPhoto)
        try verifyMenusAndShopping(in: context, ids: ids)
    }

    static func encodePayload(_ payload: BackupPayload, base: BackupEnvelope) throws -> Data {
        let envelope = BackupEnvelope(
            formatVersion: BackupConstants.currentFormatVersion,
            exportedAt: base.exportedAt,
            appVersion: base.appVersion,
            data: payload
        )
        return try BackupEnvelope.makeJSONEncoder().encode(envelope)
    }

    static func payloadWithDanglingSupplier(from payload: BackupPayload, supplierID: UUID) -> BackupPayload {
        var mutated = payload.ingredients
        if let first = mutated.first {
            mutated[0] = IngredientDTO(
                id: first.id, name: first.name, aliases: first.aliases,
                defaultUnitRaw: first.defaultUnitRaw, defaultSupplierID: supplierID,
                purchasePackQuantity: first.purchasePackQuantity,
                purchasePackUnitRaw: first.purchasePackUnitRaw, isStaple: first.isStaple
            )
        }
        return BackupPayload(
            categories: payload.categories, suppliers: payload.suppliers, ingredients: mutated,
            recipes: payload.recipes, menuPlans: payload.menuPlans, menuTemplates: payload.menuTemplates,
            shoppingLists: payload.shoppingLists, photos: payload.photos
        )
    }

    static func payloadWithDanglingRecipeIngredient(
        from payload: BackupPayload,
        missingIngredientID: UUID
    ) -> BackupPayload {
        var recipes = payload.recipes
        if let firstRecipe = recipes.first, let firstRow = firstRecipe.ingredients.first {
            var rows = firstRecipe.ingredients
            rows[0] = RecipeIngredientDTO(
                id: firstRow.id, recipeID: firstRow.recipeID, ingredientID: missingIngredientID,
                amountKindRaw: firstRow.amountKindRaw, quantity: firstRow.quantity,
                unitRaw: firstRow.unitRaw, qualitativeRaw: firstRow.qualitativeRaw,
                note: firstRow.note, sortOrder: firstRow.sortOrder, isOptional: firstRow.isOptional
            )
            recipes[0] = RecipeDTO(
                id: firstRecipe.id, name: firstRecipe.name, categoryID: firstRecipe.categoryID,
                baseQuantity: firstRecipe.baseQuantity, baseUnitRaw: firstRecipe.baseUnitRaw,
                notes: firstRecipe.notes, photoID: firstRecipe.photoID,
                createdAt: firstRecipe.createdAt, updatedAt: firstRecipe.updatedAt,
                archivedAt: firstRecipe.archivedAt, ingredients: rows, steps: firstRecipe.steps
            )
        }
        return BackupPayload(
            categories: payload.categories, suppliers: payload.suppliers, ingredients: payload.ingredients,
            recipes: recipes, menuPlans: payload.menuPlans, menuTemplates: payload.menuTemplates,
            shoppingLists: payload.shoppingLists, photos: payload.photos
        )
    }

    static func payloadWithDanglingPhotoRef(from payload: BackupPayload, missingPhotoID: UUID) -> BackupPayload {
        var recipes = payload.recipes
        if let firstRecipe = recipes.first {
            recipes[0] = RecipeDTO(
                id: firstRecipe.id, name: firstRecipe.name, categoryID: firstRecipe.categoryID,
                baseQuantity: firstRecipe.baseQuantity, baseUnitRaw: firstRecipe.baseUnitRaw,
                notes: firstRecipe.notes, photoID: missingPhotoID,
                createdAt: firstRecipe.createdAt, updatedAt: firstRecipe.updatedAt,
                archivedAt: firstRecipe.archivedAt, ingredients: firstRecipe.ingredients, steps: firstRecipe.steps
            )
        }
        return BackupPayload(
            categories: payload.categories, suppliers: payload.suppliers, ingredients: payload.ingredients,
            recipes: recipes, menuPlans: payload.menuPlans, menuTemplates: payload.menuTemplates,
            shoppingLists: payload.shoppingLists, photos: payload.photos
        )
    }
}

// MARK: - Private Builders & Verifiers

private extension BackupTestFixtures {
    @MainActor
    static func insertCatalog(
        in context: ModelContext,
        ids: FullDatasetIDs,
        storedPhoto: StoredPhotoInfo
    ) -> InsertedCatalog {
        let catSimmer = CategoryEntity(id: ids.categorySimmerID, name: "煮物", sortOrder: 0)
        let catGrill = CategoryEntity(id: ids.categoryGrillID, name: "焼き物", sortOrder: 1)
        let supProduce = SupplierEntity(id: ids.supplierProduceID, name: "八百屋", sortOrder: 0)
        let supFish = SupplierEntity(id: ids.supplierFishID, name: "魚屋", sortOrder: 1)
        let photoEntity = PhotoAssetEntity(
            id: storedPhoto.id, relativePath: storedPhoto.relativePath, mediaType: storedPhoto.mediaType,
            byteCount: storedPhoto.byteCount, checksumSHA256: storedPhoto.checksumSHA256, createdAt: fixedTimestamp
        )

        let ingPotato = IngredientEntity(
            id: ids.ingredientPotatoID, name: "じゃがいも", aliases: ["馬鈴薯", "メークイン"],
            defaultUnitRaw: MeasurementUnit.gram.rawValue, purchasePackQuantity: Decimal(string: "500"),
            purchasePackUnitRaw: MeasurementUnit.gram.rawValue, isStaple: false
        )
        let ingSoy = IngredientEntity(
            id: ids.ingredientSoySauceID, name: "濃口醤油", aliases: ["しょうゆ"],
            defaultUnitRaw: MeasurementUnit.milliliter.rawValue, purchasePackQuantity: Decimal(string: "1"),
            purchasePackUnitRaw: MeasurementUnit.liter.rawValue, isStaple: true
        )
        let ingMackerel = IngredientEntity(
            id: ids.ingredientMackerelID, name: "真さば", aliases: ["サバ"],
            defaultUnitRaw: MeasurementUnit.slice.rawValue, isStaple: false
        )

        [catSimmer, catGrill].forEach { context.insert($0) }
        [supProduce, supFish].forEach { context.insert($0) }
        context.insert(photoEntity)
        [ingPotato, ingSoy, ingMackerel].forEach { context.insert($0) }
        ingPotato.defaultSupplier = supProduce
        ingMackerel.defaultSupplier = supFish

        return InsertedCatalog(
            catSimmer: catSimmer, catGrill: catGrill, supProduce: supProduce, supFish: supFish,
            ingPotato: ingPotato, ingSoy: ingSoy, ingMackerel: ingMackerel
        )
    }

    @MainActor
    static func insertRecipes(in context: ModelContext, ids: FullDatasetIDs, catalog: InsertedCatalog) {
        let recipeNikujaga = RecipeEntity(
            id: ids.recipeNikujagaID, name: "肉じゃが", baseQuantity: Decimal(string: "1.5") ?? 1,
            baseUnitRaw: RecipeBaseUnit.kilogram.rawValue, notes: "落とし蓋で弱火15分", photoID: ids.photoID,
            createdAt: fixedTimestamp, updatedAt: fixedTimestamp, archivedAt: nil
        )
        let recipeMackerel = RecipeEntity(
            id: ids.recipeMackerelID, name: "さば塩焼き", baseQuantity: Decimal(10),
            baseUnitRaw: RecipeBaseUnit.serving.rawValue, notes: "季節限定", photoID: nil,
            createdAt: fixedTimestamp.addingTimeInterval(60),
            updatedAt: fixedTimestamp.addingTimeInterval(120),
            archivedAt: fixedTimestamp.addingTimeInterval(180)
        )
        context.insert(recipeNikujaga)
        context.insert(recipeMackerel)
        recipeNikujaga.category = catalog.catSimmer
        recipeMackerel.category = catalog.catGrill

        let rowQuant = RecipeIngredientEntity(
            id: ids.recipeIngQuantifiedID, amountKindRaw: AmountKind.quantified.rawValue,
            quantity: Decimal(string: "425.5"), unitRaw: MeasurementUnit.gram.rawValue,
            note: "乱切り", sortOrder: 0, isOptional: false
        )
        let rowQual = RecipeIngredientEntity(
            id: ids.recipeIngQualitativeID, amountKindRaw: AmountKind.qualitative.rawValue,
            quantity: nil, unitRaw: MeasurementUnit.milliliter.rawValue,
            qualitativeRaw: QualitativeAmount.toTaste.rawValue,
            note: "味を見て調整", sortOrder: 1, isOptional: true
        )
        let rowMackerel = RecipeIngredientEntity(
            id: ids.recipeIngMackerelID, amountKindRaw: AmountKind.quantified.rawValue,
            quantity: Decimal(10), unitRaw: MeasurementUnit.slice.rawValue, sortOrder: 0, isOptional: false
        )
        [rowQuant, rowQual, rowMackerel].forEach { context.insert($0) }
        rowQuant.recipe = recipeNikujaga
        rowQuant.ingredient = catalog.ingPotato
        rowQual.recipe = recipeNikujaga
        rowQual.ingredient = catalog.ingSoy
        rowMackerel.recipe = recipeMackerel
        rowMackerel.ingredient = catalog.ingMackerel

        let step1 = RecipeStepEntity(id: ids.step1ID, text: "じゃがいもを面取りする", sortOrder: 0)
        let step2 = RecipeStepEntity(id: ids.step2ID, text: "出汁と調味料で煮含める", sortOrder: 1)
        let stepMackerel = RecipeStepEntity(id: ids.stepMackerelID, text: "皮目から強火で焼く", sortOrder: 0)
        [step1, step2, stepMackerel].forEach { context.insert($0) }
        step1.recipe = recipeNikujaga
        step2.recipe = recipeNikujaga
        stepMackerel.recipe = recipeMackerel
    }

    @MainActor
    static func insertMenus(in context: ModelContext, ids: FullDatasetIDs) -> MenuPlanEntity {
        let menuPlan = MenuPlanEntity(
            id: ids.menuPlanID,
            businessDateKey: "2026-12-05",
            createdAt: fixedTimestamp,
            updatedAt: fixedTimestamp
        )
        context.insert(menuPlan)

        let planItem1 = MenuPlanItemEntity(
            id: ids.menuItemNikujagaID,
            recipeID: ids.recipeNikujagaID,
            recipeNameSnapshot: "肉じゃが",
            targetQuantity: Decimal(string: "2.25") ?? 2,
            targetUnitRaw: RecipeBaseUnit.kilogram.rawValue,
            sortOrder: 0
        )
        let planItem2 = MenuPlanItemEntity(
            id: ids.menuItemMackerelID,
            recipeID: ids.recipeMackerelID,
            recipeNameSnapshot: "さば塩焼き",
            targetQuantity: Decimal(15),
            targetUnitRaw: RecipeBaseUnit.serving.rawValue,
            sortOrder: 1
        )
        let planItem3 = MenuPlanItemEntity(
            id: ids.menuItemSnapshotOnlyID,
            recipeID: nil,
            recipeNameSnapshot: "本日の小鉢",
            targetQuantity: Decimal(8),
            targetUnitRaw: RecipeBaseUnit.serving.rawValue,
            sortOrder: 2
        )
        context.insert(planItem1)
        context.insert(planItem2)
        context.insert(planItem3)
        planItem1.menuPlan = menuPlan
        planItem2.menuPlan = menuPlan
        planItem3.menuPlan = menuPlan

        let template = MenuTemplateEntity(
            id: ids.templateID,
            name: "土曜定番セット",
            createdAt: fixedTimestamp,
            updatedAt: fixedTimestamp
        )
        context.insert(template)
        let templateItem = MenuTemplateItemEntity(
            id: ids.templateItemID,
            recipeID: ids.recipeNikujagaID,
            recipeNameSnapshot: "肉じゃが",
            targetQuantity: Decimal(3),
            targetUnitRaw: RecipeBaseUnit.kilogram.rawValue,
            sortOrder: 0
        )
        context.insert(templateItem)
        templateItem.template = template

        return menuPlan
    }

    @MainActor
    static func insertShopping(
        in context: ModelContext,
        ids: FullDatasetIDs,
        menuPlan: MenuPlanEntity,
        catalog: InsertedCatalog
    ) {
        let shoppingList = ShoppingListEntity(
            id: ids.shoppingListID,
            businessDateKey: "2026-12-05",
            generatedAt: fixedTimestamp,
            sourceFingerprint: "fp-20261205-v1",
            defaultExcludeStaples: true,
            statusRaw: "active"
        )
        context.insert(shoppingList)
        shoppingList.menuPlan = menuPlan

        let itemPotato = makePotatoShoppingItem(ids: ids)
        let itemSoy = makeSoyShoppingItem(ids: ids)
        let itemManual = ShoppingItemEntity(
            id: ids.shoppingItemManualID,
            nameSnapshot: "持ち帰り容器（中）",
            amountKindRaw: AmountKind.quantified.rawValue,
            baseUnitRaw: MeasurementUnit.pack.rawValue,
            displayUnitRaw: MeasurementUnit.pack.rawValue,
            requiredQuantity: Decimal(2),
            checked: false,
            sourceKindRaw: ShoppingItemSourceKind.manual.rawValue,
            notes: "蓋付き",
            sortOrder: 2
        )
        let itemRetained = ShoppingItemEntity(
            id: ids.shoppingItemRetainedID,
            aggregationKey: "retained:\(ids.ingredientMackerelID.uuidString)",
            ingredientID: ids.ingredientMackerelID,
            nameSnapshot: "真さば",
            amountKindRaw: AmountKind.quantified.rawValue,
            baseUnitRaw: MeasurementUnit.slice.rawValue,
            displayUnitRaw: MeasurementUnit.slice.rawValue,
            requiredQuantity: 0,
            purchasedQuantity: Decimal(5),
            lastCheckedIncrement: Decimal(5),
            checked: true,
            sourceKindRaw: ShoppingItemSourceKind.retainedPurchased.rawValue,
            notes: "メニュー変更前に購入済み",
            sortOrder: 3
        )
        context.insert(itemPotato)
        context.insert(itemSoy)
        context.insert(itemManual)
        context.insert(itemRetained)
        itemPotato.list = shoppingList
        itemPotato.supplier = catalog.supProduce
        itemSoy.list = shoppingList
        itemManual.list = shoppingList
        itemRetained.list = shoppingList
        itemRetained.supplier = catalog.supFish

        let contribQuant = ShoppingContributionEntity(
            id: ids.contributionQuantifiedID,
            menuPlanItemID: ids.menuItemNikujagaID,
            recipeNameSnapshot: "肉じゃが",
            originalQuantity: Decimal(string: "425.5"),
            originalUnitRaw: MeasurementUnit.gram.rawValue,
            normalizedQuantity: Decimal(string: "638.25"),
            normalizedUnitRaw: MeasurementUnit.gram.rawValue
        )
        let contribQual = ShoppingContributionEntity(
            id: ids.contributionQualitativeID,
            menuPlanItemID: ids.menuItemNikujagaID,
            recipeNameSnapshot: "肉じゃが",
            originalQuantity: nil,
            originalUnitRaw: MeasurementUnit.milliliter.rawValue,
            normalizedQuantity: nil,
            normalizedUnitRaw: MeasurementUnit.milliliter.rawValue,
            qualitativeRaw: QualitativeAmount.toTaste.rawValue
        )
        context.insert(contribQuant)
        context.insert(contribQual)
        contribQuant.shoppingItem = itemPotato
        contribQual.shoppingItem = itemSoy
    }

    static func makePotatoShoppingItem(ids: FullDatasetIDs) -> ShoppingItemEntity {
        let key = ShoppingCalculator.aggregationKey(
            ingredientID: ids.ingredientPotatoID,
            amountKind: .quantified,
            unitGroup: .weight,
            qualitative: nil
        )
        return ShoppingItemEntity(
            id: ids.shoppingItemPotatoID,
            aggregationKey: key,
            ingredientID: ids.ingredientPotatoID,
            nameSnapshot: "じゃがいも",
            amountKindRaw: AmountKind.quantified.rawValue,
            baseUnitRaw: MeasurementUnit.gram.rawValue,
            displayUnitRaw: MeasurementUnit.kilogram.rawValue,
            requiredQuantity: Decimal(string: "638.25") ?? 0,
            onHandQuantity: Decimal(string: "125.75") ?? 0,
            purchasedQuantity: Decimal(string: "500") ?? 0,
            lastCheckedIncrement: Decimal(string: "500") ?? 0,
            purchaseOverride: Decimal(string: "500"),
            packQuantitySnapshot: Decimal(string: "500"),
            packUnitRawSnapshot: MeasurementUnit.gram.rawValue,
            checked: true,
            excludedAsStaple: false,
            needsReview: true,
            sourceKindRaw: ShoppingItemSourceKind.recipe.rawValue,
            notes: "新じゃが優先",
            sortOrder: 0
        )
    }

    static func makeSoyShoppingItem(ids: FullDatasetIDs) -> ShoppingItemEntity {
        let key = ShoppingCalculator.aggregationKey(
            ingredientID: ids.ingredientSoySauceID,
            amountKind: .qualitative,
            unitGroup: .volume,
            qualitative: .toTaste
        )
        return ShoppingItemEntity(
            id: ids.shoppingItemSoyID,
            aggregationKey: key,
            ingredientID: ids.ingredientSoySauceID,
            nameSnapshot: "濃口醤油",
            amountKindRaw: AmountKind.qualitative.rawValue,
            baseUnitRaw: MeasurementUnit.milliliter.rawValue,
            displayUnitRaw: MeasurementUnit.milliliter.rawValue,
            qualitativeRaw: QualitativeAmount.toTaste.rawValue,
            requiredQuantity: 0,
            checked: false,
            excludedAsStaple: true,
            needsReview: false,
            sourceKindRaw: ShoppingItemSourceKind.recipe.rawValue,
            notes: "常備確認",
            sortOrder: 1
        )
    }

    @MainActor
    static func verifyCatalogAndRecipes(
        in context: ModelContext,
        ids: FullDatasetIDs,
        storedPhoto: StoredPhotoInfo
    ) throws {
        let categories = try context.fetch(FetchDescriptor<CategoryEntity>())
        let suppliers = try context.fetch(FetchDescriptor<SupplierEntity>())
        let photos = try context.fetch(FetchDescriptor<PhotoAssetEntity>())
        let ingredients = try context.fetch(FetchDescriptor<IngredientEntity>())
        let recipes = try context.fetch(FetchDescriptor<RecipeEntity>())
        let recipeIngredients = try context.fetch(FetchDescriptor<RecipeIngredientEntity>())
        let recipeSteps = try context.fetch(FetchDescriptor<RecipeStepEntity>())

        #expect(categories.count == 2)
        #expect(suppliers.count == 2)
        #expect(photos.count == 1)
        #expect(ingredients.count == 3)
        #expect(recipes.count == 2)
        #expect(recipeIngredients.count == 3)
        #expect(recipeSteps.count == 3)

        let photo = try #require(photos.first(where: { $0.id == ids.photoID }))
        #expect(photo.relativePath == storedPhoto.relativePath)
        #expect(photo.byteCount == storedPhoto.byteCount)
        #expect(photo.checksumSHA256 == storedPhoto.checksumSHA256)

        let potato = try #require(ingredients.first(where: { $0.id == ids.ingredientPotatoID }))
        #expect(potato.aliases == ["馬鈴薯", "メークイン"])
        #expect(potato.purchasePackQuantity == Decimal(string: "500"))
        #expect(potato.purchasePackUnitRaw == MeasurementUnit.gram.rawValue)
        #expect(potato.defaultSupplier?.id == ids.supplierProduceID)
        #expect(potato.isStaple == false)

        let soy = try #require(ingredients.first(where: { $0.id == ids.ingredientSoySauceID }))
        #expect(soy.isStaple == true)
        #expect(soy.defaultSupplier == nil)

        let nikujaga = try #require(recipes.first(where: { $0.id == ids.recipeNikujagaID }))
        #expect(nikujaga.category?.id == ids.categorySimmerID)
        #expect(nikujaga.baseQuantity == Decimal(string: "1.5"))
        #expect(nikujaga.photoID == ids.photoID)
        #expect(nikujaga.archivedAt == nil)
        #expect(nikujaga.ingredients.count == 2)
        #expect(nikujaga.steps.count == 2)

        let quantRow = try #require(recipeIngredients.first(where: { $0.id == ids.recipeIngQuantifiedID }))
        #expect(quantRow.recipe?.id == ids.recipeNikujagaID)
        #expect(quantRow.ingredient?.id == ids.ingredientPotatoID)
        #expect(quantRow.quantity == Decimal(string: "425.5"))

        let qualRow = try #require(recipeIngredients.first(where: { $0.id == ids.recipeIngQualitativeID }))
        #expect(qualRow.qualitativeRaw == QualitativeAmount.toTaste.rawValue)
        #expect(qualRow.isOptional == true)

        let mackerel = try #require(recipes.first(where: { $0.id == ids.recipeMackerelID }))
        #expect(mackerel.archivedAt != nil)
    }

    @MainActor
    static func verifyMenusAndShopping(in context: ModelContext, ids: FullDatasetIDs) throws {
        let menuPlans = try context.fetch(FetchDescriptor<MenuPlanEntity>())
        let menuPlanItems = try context.fetch(FetchDescriptor<MenuPlanItemEntity>())
        let templates = try context.fetch(FetchDescriptor<MenuTemplateEntity>())
        let templateItems = try context.fetch(FetchDescriptor<MenuTemplateItemEntity>())
        let shoppingLists = try context.fetch(FetchDescriptor<ShoppingListEntity>())
        let shoppingItems = try context.fetch(FetchDescriptor<ShoppingItemEntity>())
        let contributions = try context.fetch(FetchDescriptor<ShoppingContributionEntity>())

        #expect(menuPlans.count == 1)
        #expect(menuPlanItems.count == 3)
        #expect(templates.count == 1)
        #expect(templateItems.count == 1)
        #expect(shoppingLists.count == 1)
        #expect(shoppingItems.count == 4)
        #expect(contributions.count == 2)

        let plan = try #require(menuPlans.first)
        #expect(plan.id == ids.menuPlanID)
        #expect(plan.businessDateKey == "2026-12-05")

        let planItem1 = try #require(menuPlanItems.first(where: { $0.id == ids.menuItemNikujagaID }))
        #expect(planItem1.menuPlan?.id == ids.menuPlanID)
        #expect(planItem1.targetQuantity == Decimal(string: "2.25"))

        let snapshotOnlyItem = try #require(menuPlanItems.first(where: { $0.id == ids.menuItemSnapshotOnlyID }))
        #expect(snapshotOnlyItem.recipeID == nil)

        let templateItem = try #require(templateItems.first(where: { $0.id == ids.templateItemID }))
        #expect(templateItem.template?.id == ids.templateID)
        #expect(templateItem.targetQuantity == Decimal(3))

        let list = try #require(shoppingLists.first)
        #expect(list.id == ids.shoppingListID)
        #expect(list.menuPlan?.id == ids.menuPlanID)
        #expect(list.defaultExcludeStaples == true)
        #expect(list.sourceFingerprint == "fp-20261205-v1")

        let potatoItem = try #require(shoppingItems.first(where: { $0.id == ids.shoppingItemPotatoID }))
        #expect(potatoItem.list?.id == ids.shoppingListID)
        #expect(potatoItem.supplier?.id == ids.supplierProduceID)
        #expect(potatoItem.requiredQuantity == Decimal(string: "638.25"))
        #expect(potatoItem.onHandQuantity == Decimal(string: "125.75"))
        #expect(potatoItem.purchasedQuantity == Decimal(string: "500"))
        #expect(potatoItem.lastCheckedIncrement == Decimal(string: "500"))
        #expect(potatoItem.purchaseOverride == Decimal(string: "500"))
        #expect(potatoItem.checked == true)
        #expect(potatoItem.needsReview == true)
        #expect(potatoItem.sourceKindRaw == ShoppingItemSourceKind.recipe.rawValue)

        let soyItem = try #require(shoppingItems.first(where: { $0.id == ids.shoppingItemSoyID }))
        #expect(soyItem.excludedAsStaple == true)
        #expect(soyItem.qualitativeRaw == QualitativeAmount.toTaste.rawValue)

        let manualItem = try #require(shoppingItems.first(where: { $0.id == ids.shoppingItemManualID }))
        #expect(manualItem.sourceKindRaw == ShoppingItemSourceKind.manual.rawValue)
        #expect(manualItem.ingredientID == nil)

        let retainedItem = try #require(shoppingItems.first(where: { $0.id == ids.shoppingItemRetainedID }))
        #expect(retainedItem.sourceKindRaw == ShoppingItemSourceKind.retainedPurchased.rawValue)
        #expect(retainedItem.purchasedQuantity == Decimal(5))
        #expect(retainedItem.checked == true)

        let quantContrib = try #require(contributions.first(where: { $0.id == ids.contributionQuantifiedID }))
        #expect(quantContrib.shoppingItem?.id == ids.shoppingItemPotatoID)
        #expect(quantContrib.normalizedQuantity == Decimal(string: "638.25"))

        let qualContrib = try #require(contributions.first(where: { $0.id == ids.contributionQualitativeID }))
        #expect(qualContrib.shoppingItem?.id == ids.shoppingItemSoyID)
        #expect(qualContrib.qualitativeRaw == QualitativeAmount.toTaste.rawValue)
    }
}

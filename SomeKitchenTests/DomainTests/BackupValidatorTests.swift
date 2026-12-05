import CryptoKit
import Foundation
import Testing
@testable import SomeKitchen

@Suite("BackupValidator")
struct BackupValidatorTests {
    // Minimal valid PNG header + payload bytes (1x1 PNG signature + minimal bytes for header validation)
    private static let samplePNGData = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52
    ])

    // Minimal valid JPEG SOI + APP0 header
    private static let sampleJPEGData = Data([
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46,
        0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01
    ])

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private struct FixtureIDs {
        let categoryID = UUID()
        let supplierID = UUID()
        let ingredientID = UUID()
        let photoID = UUID()
        let recipeID = UUID()
        let recipeIngredientID = UUID()
        let recipeStepID = UUID()
        let menuPlanID = UUID()
        let menuPlanItemID = UUID()
        let templateID = UUID()
        let templateItemID = UUID()
        let shoppingListID = UUID()
        let shoppingItemID = UUID()
        let contributionID = UUID()
    }

    private static func makeValidEnvelope(
        ids: FixtureIDs = FixtureIDs(),
        formatVersion: Int = BackupConstants.currentFormatVersion
    ) -> BackupEnvelope {
        let now = Date(timeIntervalSince1970: 1_764_900_000)
        let photo = PhotoAssetDTO(
            id: ids.photoID,
            relativePath: "photos/\(ids.photoID.uuidString).jpg",
            mediaType: "image/jpeg",
            byteCount: sampleJPEGData.count,
            checksumSHA256: sha256Hex(sampleJPEGData),
            createdAt: now,
            base64Data: sampleJPEGData.base64EncodedString()
        )
        let category = CategoryDTO(id: ids.categoryID, name: "煮物", sortOrder: 0)
        let supplier = SupplierDTO(id: ids.supplierID, name: "八百屋", sortOrder: 0)
        let ingredient = IngredientDTO(
            id: ids.ingredientID, name: "じゃがいも", aliases: ["馬鈴薯"],
            defaultUnitRaw: MeasurementUnit.gram.rawValue, defaultSupplierID: ids.supplierID,
            purchasePackQuantity: "500", purchasePackUnitRaw: MeasurementUnit.gram.rawValue, isStaple: false
        )
        let recipe = makeSampleRecipe(ids: ids, now: now)
        let menuPlan = makeSampleMenuPlan(ids: ids, now: now)
        let template = makeSampleTemplate(ids: ids, now: now)
        let shoppingList = makeSampleShoppingList(ids: ids, now: now)

        return BackupEnvelope(
            formatVersion: formatVersion,
            exportedAt: now,
            appVersion: "1.0.0",
            data: BackupPayload(
                categories: [category], suppliers: [supplier], ingredients: [ingredient],
                recipes: [recipe], menuPlans: [menuPlan], menuTemplates: [template],
                shoppingLists: [shoppingList], photos: [photo]
            )
        )
    }

    private static func makeSampleRecipe(ids: FixtureIDs, now: Date) -> RecipeDTO {
        RecipeDTO(
            id: ids.recipeID, name: "肉じゃが", categoryID: ids.categoryID,
            baseQuantity: "1", baseUnitRaw: RecipeBaseUnit.kilogram.rawValue,
            notes: "落とし蓋", photoID: ids.photoID, createdAt: now, updatedAt: now,
            ingredients: [
                RecipeIngredientDTO(
                    id: ids.recipeIngredientID, recipeID: ids.recipeID, ingredientID: ids.ingredientID,
                    amountKindRaw: AmountKind.quantified.rawValue, quantity: "400",
                    unitRaw: MeasurementUnit.gram.rawValue
                )
            ],
            steps: [
                RecipeStepDTO(id: ids.recipeStepID, recipeID: ids.recipeID, text: "炒めて煮る", sortOrder: 0)
            ]
        )
    }

    private static func makeSampleMenuPlan(ids: FixtureIDs, now: Date) -> MenuPlanDTO {
        MenuPlanDTO(
            id: ids.menuPlanID, businessDateKey: "2026-12-05", createdAt: now, updatedAt: now,
            items: [
                MenuPlanItemDTO(
                    id: ids.menuPlanItemID, menuPlanID: ids.menuPlanID, recipeID: ids.recipeID,
                    recipeNameSnapshot: "肉じゃが", targetQuantity: "2.5",
                    targetUnitRaw: RecipeBaseUnit.kilogram.rawValue
                )
            ]
        )
    }

    private static func makeSampleTemplate(ids: FixtureIDs, now: Date) -> MenuTemplateDTO {
        MenuTemplateDTO(
            id: ids.templateID, name: "土曜定番", createdAt: now, updatedAt: now,
            items: [
                MenuTemplateItemDTO(
                    id: ids.templateItemID, templateID: ids.templateID, recipeID: ids.recipeID,
                    recipeNameSnapshot: "肉じゃが", targetQuantity: "2",
                    targetUnitRaw: RecipeBaseUnit.kilogram.rawValue
                )
            ]
        )
    }

    private static func makeSampleShoppingList(ids: FixtureIDs, now: Date) -> ShoppingListDTO {
        let key = ShoppingCalculator.aggregationKey(
            ingredientID: ids.ingredientID, amountKind: .quantified, unitGroup: .weight, qualitative: nil
        )
        return ShoppingListDTO(
            id: ids.shoppingListID, menuPlanID: ids.menuPlanID, businessDateKey: "2026-12-05",
            generatedAt: now, sourceFingerprint: "abc123",
            items: [
                ShoppingItemDTO(
                    id: ids.shoppingItemID, listID: ids.shoppingListID, aggregationKey: key,
                    ingredientID: ids.ingredientID, nameSnapshot: "じゃがいも",
                    amountKindRaw: AmountKind.quantified.rawValue,
                    baseUnitRaw: MeasurementUnit.gram.rawValue, displayUnitRaw: MeasurementUnit.gram.rawValue,
                    requiredQuantity: "1000", supplierID: ids.supplierID,
                    contributions: [
                        ShoppingContributionDTO(
                            id: ids.contributionID, shoppingItemID: ids.shoppingItemID,
                            menuPlanItemID: ids.menuPlanItemID, recipeNameSnapshot: "肉じゃが",
                            originalQuantity: "400", originalUnitRaw: MeasurementUnit.gram.rawValue,
                            normalizedQuantity: "1000", normalizedUnitRaw: MeasurementUnit.gram.rawValue
                        )
                    ]
                )
            ]
        )
    }

    private static func encode(_ envelope: BackupEnvelope) throws -> Data {
        try BackupEnvelope.makeJSONEncoder().encode(envelope)
    }

    // MARK: - Valid Round-Trip

    @Test("Valid backup envelope round-trips and returns accurate BackupSummary & decoded photos")
    func validBackupSucceeds() throws {
        let ids = FixtureIDs()
        let raw = try Self.encode(Self.makeValidEnvelope(ids: ids))
        let validated = try BackupValidator.validate(rawData: raw)

        #expect(validated.summary.formatVersion == 1)
        #expect(validated.summary.categoryCount == 1)
        #expect(validated.summary.supplierCount == 1)
        #expect(validated.summary.ingredientCount == 1)
        #expect(validated.summary.recipeCount == 1)
        #expect(validated.summary.menuPlanCount == 1)
        #expect(validated.summary.menuTemplateCount == 1)
        #expect(validated.summary.shoppingListCount == 1)
        #expect(validated.summary.photoCount == 1)
        #expect(validated.summary.totalPhotoBytes == Self.sampleJPEGData.count)
        #expect(validated.decodedPhotos[ids.photoID] == Self.sampleJPEGData)
    }

    // MARK: - T13: Corrupted / Future / Oversized / Integrity Failures

    @Test("T13: Corrupted JSON is rejected with invalidJSON")
    func corruptedJSONRejected() {
        let broken = Data("{ \"formatVersion\": 1, \"data\": ".utf8)
        do {
            _ = try BackupValidator.validate(rawData: broken)
            Issue.record("Expected invalidJSON error")
        } catch let error as BackupValidationError {
            if case .invalidJSON = error {
                #expect(error.errorDescription?.isEmpty == false)
                #expect(error.recoverySuggestion?.isEmpty == false)
            } else {
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected non-BackupValidationError: \(error)")
        }
    }

    @Test("T13: Future and zero format versions are rejected cleanly", arguments: [2, 99, 0, -1])
    func unsupportedFormatVersionsRejected(version: Int) throws {
        let raw = try Self.encode(Self.makeValidEnvelope(formatVersion: version))
        #expect(throws: BackupValidationError.unsupportedFormatVersion(
            found: version,
            supported: BackupConstants.currentFormatVersion
        )) {
            _ = try BackupValidator.validate(rawData: raw)
        }
    }

    @Test("T13: Duplicate UUIDs and dangling references are rejected")
    func duplicateAndDanglingReferencesRejected() throws {
        let ids = FixtureIDs()
        let base = Self.makeValidEnvelope(ids: ids)

        // Duplicate category ID
        let dupPayload = BackupPayload(
            categories: [base.data.categories[0], base.data.categories[0]],
            suppliers: base.data.suppliers,
            ingredients: base.data.ingredients,
            recipes: base.data.recipes,
            menuPlans: base.data.menuPlans,
            menuTemplates: base.data.menuTemplates,
            shoppingLists: base.data.shoppingLists,
            photos: base.data.photos
        )
        let dupData = try Self.encode(BackupEnvelope(exportedAt: base.exportedAt, appVersion: "1.0", data: dupPayload))
        #expect(throws: BackupValidationError.duplicateIdentifier(entityType: "カテゴリ", id: ids.categoryID)) {
            _ = try BackupValidator.validate(rawData: dupData)
        }

        // Dangling supplier reference on ingredient
        let missingSupplier = UUID()
        let badIngredient = IngredientDTO(
            id: ids.ingredientID,
            name: "じゃがいも",
            defaultUnitRaw: MeasurementUnit.gram.rawValue,
            defaultSupplierID: missingSupplier
        )
        let danglingPayload = BackupPayload(
            categories: base.data.categories,
            suppliers: base.data.suppliers,
            ingredients: [badIngredient],
            recipes: base.data.recipes,
            menuPlans: base.data.menuPlans,
            menuTemplates: base.data.menuTemplates,
            shoppingLists: base.data.shoppingLists,
            photos: base.data.photos
        )
        let danglingData = try Self.encode(BackupEnvelope(exportedAt: base.exportedAt, appVersion: "1.0", data: danglingPayload))
        #expect(throws: BackupValidationError.danglingReference(
            sourceEntity: "食材", sourceID: ids.ingredientID, targetEntity: "仕入先", targetID: missingSupplier
        )) {
            _ = try BackupValidator.validate(rawData: danglingData)
        }
    }

    @Test("T13: Invalid BusinessDate, incompatible units, and bad Decimal strings are rejected")
    func dateUnitAndDecimalValidation() throws {
        let ids = FixtureIDs()
        let base = Self.makeValidEnvelope(ids: ids)

        // Invalid BusinessDate (non-leap Feb 29)
        let badPlan = MenuPlanDTO(
            id: ids.menuPlanID,
            businessDateKey: "2026-02-29",
            createdAt: base.exportedAt,
            updatedAt: base.exportedAt,
            items: base.data.menuPlans[0].items
        )
        let badDatePayload = BackupPayload(
            categories: base.data.categories, suppliers: base.data.suppliers,
            ingredients: base.data.ingredients, recipes: base.data.recipes,
            menuPlans: [badPlan], menuTemplates: base.data.menuTemplates,
            shoppingLists: base.data.shoppingLists, photos: base.data.photos
        )
        let badDateData = try Self.encode(BackupEnvelope(exportedAt: base.exportedAt, appVersion: "1.0", data: badDatePayload))
        #expect(throws: BackupValidationError.invalidBusinessDate(entityType: "営業日メニュー", id: ids.menuPlanID, key: "2026-02-29")) {
            _ = try BackupValidator.validate(rawData: badDateData)
        }

        // Incompatible menu target unit (recipe is kg, target is serving)
        let incompatibleItem = MenuPlanItemDTO(
            id: ids.menuPlanItemID, menuPlanID: ids.menuPlanID, recipeID: ids.recipeID,
            recipeNameSnapshot: "肉じゃが", targetQuantity: "10", targetUnitRaw: RecipeBaseUnit.serving.rawValue
        )
        let incompatiblePlan = MenuPlanDTO(
            id: ids.menuPlanID, businessDateKey: "2026-12-05",
            createdAt: base.exportedAt, updatedAt: base.exportedAt, items: [incompatibleItem]
        )
        let incompatiblePayload = BackupPayload(
            categories: base.data.categories, suppliers: base.data.suppliers,
            ingredients: base.data.ingredients, recipes: base.data.recipes,
            menuPlans: [incompatiblePlan], menuTemplates: base.data.menuTemplates,
            shoppingLists: base.data.shoppingLists, photos: base.data.photos
        )
        let incompatibleData = try Self.encode(BackupEnvelope(exportedAt: base.exportedAt, appVersion: "1.0", data: incompatiblePayload))
        #expect(throws: BackupValidationError.incompatibleUnits(
            entityType: "メニュー項目", id: ids.menuPlanItemID, detail: "kg と 食"
        )) {
            _ = try BackupValidator.validate(rawData: incompatibleData)
        }

        // Non-positive recipe base quantity
        let zeroRecipe = RecipeDTO(
            id: ids.recipeID, name: "肉じゃが", categoryID: ids.categoryID,
            baseQuantity: "0", baseUnitRaw: RecipeBaseUnit.kilogram.rawValue,
            photoID: ids.photoID, createdAt: base.exportedAt, updatedAt: base.exportedAt,
            ingredients: base.data.recipes[0].ingredients, steps: base.data.recipes[0].steps
        )
        let zeroPayload = BackupPayload(
            categories: base.data.categories, suppliers: base.data.suppliers,
            ingredients: base.data.ingredients, recipes: [zeroRecipe],
            menuPlans: base.data.menuPlans, menuTemplates: base.data.menuTemplates,
            shoppingLists: base.data.shoppingLists, photos: base.data.photos
        )
        let zeroData = try Self.encode(BackupEnvelope(exportedAt: base.exportedAt, appVersion: "1.0", data: zeroPayload))
        #expect(throws: BackupValidationError.nonPositiveQuantity(entityType: "レシピ", id: ids.recipeID, field: "基本量")) {
            _ = try BackupValidator.validate(rawData: zeroData)
        }
    }

    @Test("T13: Photo security checks reject path traversal, checksum tampering, bad media type, and non-image headers")
    func photoSecurityAndIntegrityValidation() throws {
        let now = Date(timeIntervalSince1970: 1_764_900_000)
        let photoID = UUID()

        // Path traversal
        let traversal = PhotoAssetDTO(
            id: photoID, relativePath: "../secret.jpg", mediaType: "image/jpeg",
            byteCount: Self.sampleJPEGData.count, checksumSHA256: Self.sha256Hex(Self.sampleJPEGData),
            createdAt: now, base64Data: Self.sampleJPEGData.base64EncodedString()
        )
        let traversalData = try Self.encode(
            BackupEnvelope(exportedAt: now, appVersion: "1.0", data: BackupPayload(photos: [traversal]))
        )
        #expect(throws: BackupValidationError.invalidPhotoPath(photoID: photoID, relativePath: "../secret.jpg")) {
            _ = try BackupValidator.validate(rawData: traversalData)
        }

        // Checksum mismatch
        let tampered = PhotoAssetDTO(
            id: photoID, relativePath: "photos/a.png", mediaType: "image/png",
            byteCount: Self.samplePNGData.count, checksumSHA256: String(repeating: "0", count: 64),
            createdAt: now, base64Data: Self.samplePNGData.base64EncodedString()
        )
        let tamperedData = try Self.encode(
            BackupEnvelope(exportedAt: now, appVersion: "1.0", data: BackupPayload(photos: [tampered]))
        )
        #expect(throws: BackupValidationError.photoChecksumMismatch(
            photoID: photoID,
            expected: String(repeating: "0", count: 64),
            actual: Self.sha256Hex(Self.samplePNGData)
        )) {
            _ = try BackupValidator.validate(rawData: tamperedData)
        }

        // Non-image header bytes
        let fakeBytes = Data("<html>not an image</html>".utf8)
        let fakeImage = PhotoAssetDTO(
            id: photoID, relativePath: "photos/fake.jpg", mediaType: "image/jpeg",
            byteCount: fakeBytes.count, checksumSHA256: Self.sha256Hex(fakeBytes),
            createdAt: now, base64Data: fakeBytes.base64EncodedString()
        )
        let fakeData = try Self.encode(
            BackupEnvelope(exportedAt: now, appVersion: "1.0", data: BackupPayload(photos: [fakeImage]))
        )
        #expect(throws: BackupValidationError.invalidPhotoHeader(photoID: photoID)) {
            _ = try BackupValidator.validate(rawData: fakeData)
        }

        // Unsupported media type
        let svgPhoto = PhotoAssetDTO(
            id: photoID, relativePath: "photos/icon.svg", mediaType: "image/svg+xml",
            byteCount: Self.samplePNGData.count, checksumSHA256: Self.sha256Hex(Self.samplePNGData),
            createdAt: now, base64Data: Self.samplePNGData.base64EncodedString()
        )
        let svgData = try Self.encode(
            BackupEnvelope(exportedAt: now, appVersion: "1.0", data: BackupPayload(photos: [svgPhoto]))
        )
        #expect(throws: BackupValidationError.unsupportedPhotoMediaType(photoID: photoID, mediaType: "image/svg+xml")) {
            _ = try BackupValidator.validate(rawData: svgData)
        }
    }
}

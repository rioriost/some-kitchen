import CryptoKit
import Foundation

/// Validation errors returned when inspecting an imported backup file before restore (T13).
public enum BackupValidationError: LocalizedError, Equatable, Sendable {
    case payloadTooLarge(actualBytes: Int, maxBytes: Int)
    case invalidJSON(detail: String)
    case unsupportedFormatVersion(found: Int, supported: Int)
    case duplicateIdentifier(entityType: String, id: UUID)
    case danglingReference(sourceEntity: String, sourceID: UUID, targetEntity: String, targetID: UUID)
    case parentMismatch(childEntity: String, childID: UUID, expectedParentID: UUID, actualParentID: UUID)
    case invalidBusinessDate(entityType: String, id: UUID, key: String)
    case invalidUnit(entityType: String, id: UUID, rawValue: String)
    case invalidEnumValue(entityType: String, id: UUID, field: String, rawValue: String)
    case invalidDecimal(entityType: String, id: UUID, field: String, rawValue: String)
    case nonPositiveQuantity(entityType: String, id: UUID, field: String)
    case negativeQuantity(entityType: String, id: UUID, field: String)
    case incompatibleUnits(entityType: String, id: UUID, detail: String)
    case emptyRequiredField(entityType: String, id: UUID, field: String)
    case invalidPhotoPath(photoID: UUID, relativePath: String)
    case unsupportedPhotoMediaType(photoID: UUID, mediaType: String)
    case invalidPhotoBase64(photoID: UUID)
    case photoTooLarge(photoID: UUID, actualBytes: Int, maxBytes: Int)
    case photoByteCountMismatch(photoID: UUID, declared: Int, actual: Int)
    case photoChecksumMismatch(photoID: UUID, expected: String, actual: String)
    case invalidPhotoHeader(photoID: UUID)

    public var errorDescription: String? {
        switch self {
        case .payloadTooLarge(let actual, let maxBytes):
            return "バックアップファイルのサイズ（約\(actual / 1_048_576)MB）が上限（\(maxBytes / 1_048_576)MB）を超えています。"
        case .invalidJSON:
            return "バックアップファイルを読み込めませんでした。ファイル形式が破損している可能性があります。"
        case .unsupportedFormatVersion(let found, let supported):
            if found > supported {
                return "このバックアップは新しい形式（バージョン\(found)）で作成されているため、現在のアプリ（対応バージョン\(supported)）では復元できません。"
            }
            return "未対応のバックアップ形式（バージョン\(found)）です。"
        case .duplicateIdentifier(let entityType, _):
            return "バックアップ内で\(entityType)のIDが重複しています。"
        case .danglingReference(let sourceEntity, _, let targetEntity, _):
            return "\(sourceEntity)が参照する\(targetEntity)がバックアップ内に存在しません。"
        case .parentMismatch(let childEntity, _, _, _):
            return "\(childEntity)の親データ参照が一致しません。"
        case .invalidBusinessDate(let entityType, _, let key):
            return "\(entityType)の営業日（\(key)）が正しい日付形式ではありません。"
        case .invalidUnit(let entityType, _, let rawValue):
            return "\(entityType)に未対応の単位（\(rawValue)）が含まれています。"
        case .invalidEnumValue(let entityType, _, let field, let rawValue):
            return "\(entityType)の\(field)に不正な値（\(rawValue)）が含まれています。"
        case .invalidDecimal(let entityType, _, let field, let rawValue):
            return "\(entityType)の\(field)（\(rawValue)）を数値として読み込めません。"
        case .nonPositiveQuantity(let entityType, _, let field):
            return "\(entityType)の\(field)は0より大きい数値である必要があります。"
        case .negativeQuantity(let entityType, _, let field):
            return "\(entityType)の\(field)に負の値が設定されています。"
        case .incompatibleUnits(let entityType, _, let detail):
            return "\(entityType)で換算できない単位の組み合わせが見つかりました（\(detail)）。"
        case .emptyRequiredField(let entityType, _, let field):
            return "\(entityType)の必須項目（\(field)）が空になっています。"
        case .invalidPhotoPath:
            return "写真ファイルの保存パスに不正な値が含まれています。"
        case .unsupportedPhotoMediaType(_, let mediaType):
            return "未対応の写真形式（\(mediaType)）が含まれています。"
        case .invalidPhotoBase64:
            return "写真データのデコードに失敗しました。ファイルが破損している可能性があります。"
        case .photoTooLarge(_, _, let maxBytes):
            return "単一写真のサイズが上限（\(maxBytes / 1_048_576)MB）を超えています。"
        case .photoByteCountMismatch:
            return "写真データのサイズが記録値と一致しません。"
        case .photoChecksumMismatch:
            return "写真データのチェックサム（SHA-256）が一致しません。改ざんまたは破損の可能性があります。"
        case .invalidPhotoHeader:
            return "写真データが有効な画像形式ではありません。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .payloadTooLarge, .photoTooLarge:
            return "アプリから新しく書き出したバックアップファイルを選択してください。"
        case .invalidJSON, .invalidPhotoBase64, .photoByteCountMismatch, .photoChecksumMismatch, .invalidPhotoHeader:
            return "ファイルが完全にダウンロードされているか確認するか、別のバックアップファイルを選んでください。"
        case .unsupportedFormatVersion(let found, let supported):
            if found > supported {
                return "アプリを最新バージョンに更新してから、もう一度復元をお試しください。"
            }
            return "対応するバージョンのバックアップファイルを選択してください。"
        default:
            return "既存データは変更されていません。正常に書き出されたバックアップファイルを選び直してください。"
        }
    }
}

/// Counts and metadata extracted from a validated backup for pre-restore preview confirmation.
public struct BackupSummary: Equatable, Sendable {
    public let formatVersion: Int
    public let exportedAt: Date
    public let appVersion: String
    public let categoryCount: Int
    public let supplierCount: Int
    public let ingredientCount: Int
    public let recipeCount: Int
    public let menuPlanCount: Int
    public let menuTemplateCount: Int
    public let shoppingListCount: Int
    public let photoCount: Int
    public let totalPhotoBytes: Int

    public init(
        formatVersion: Int,
        exportedAt: Date,
        appVersion: String,
        categoryCount: Int,
        supplierCount: Int,
        ingredientCount: Int,
        recipeCount: Int,
        menuPlanCount: Int,
        menuTemplateCount: Int,
        shoppingListCount: Int,
        photoCount: Int,
        totalPhotoBytes: Int
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.categoryCount = categoryCount
        self.supplierCount = supplierCount
        self.ingredientCount = ingredientCount
        self.recipeCount = recipeCount
        self.menuPlanCount = menuPlanCount
        self.menuTemplateCount = menuTemplateCount
        self.shoppingListCount = shoppingListCount
        self.photoCount = photoCount
        self.totalPhotoBytes = totalPhotoBytes
    }
}

/// Verified backup envelope with decoded, checksum-verified photo binaries ready for staged restore.
public struct ValidatedBackup: Equatable, Sendable {
    public let envelope: BackupEnvelope
    public let decodedPhotos: [UUID: Data]
    public let summary: BackupSummary

    public init(envelope: BackupEnvelope, decodedPhotos: [UUID: Data], summary: BackupSummary) {
        self.envelope = envelope
        self.decodedPhotos = decodedPhotos
        self.summary = summary
    }
}

/// Validates backup JSON structure, format version, size ceilings, uniqueness,
/// referential integrity, quantity/unit invariants, and embedded photo checksums.
public enum BackupValidator: Sendable {
    private static let allowedPhotoMediaTypes: Set<String> = [
        "image/jpeg", "image/png", "image/heic", "image/heif", "image/webp"
    ]

    fileprivate struct ReferenceIndex {
        let categoryIDs: Set<UUID>
        let supplierIDs: Set<UUID>
        let ingredientIDs: Set<UUID>
        let photoIDs: Set<UUID>
        let recipeBaseUnits: [UUID: RecipeBaseUnit]
        let menuPlanIDs: Set<UUID>
        let menuPlanItemIDs: Set<UUID>
    }

    public static func validate(rawData: Data) throws -> ValidatedBackup {
        guard rawData.count <= BackupConstants.maxPayloadBytes else {
            throw BackupValidationError.payloadTooLarge(
                actualBytes: rawData.count,
                maxBytes: BackupConstants.maxPayloadBytes
            )
        }

        let envelope: BackupEnvelope
        do {
            envelope = try BackupEnvelope.makeJSONDecoder().decode(BackupEnvelope.self, from: rawData)
        } catch {
            throw BackupValidationError.invalidJSON(detail: error.localizedDescription)
        }

        guard envelope.formatVersion == BackupConstants.currentFormatVersion else {
            throw BackupValidationError.unsupportedFormatVersion(
                found: envelope.formatVersion,
                supported: BackupConstants.currentFormatVersion
            )
        }

        let payload = envelope.data
        let categoryIDs = try validateNamedCatalogItems(payload.categories.map { ($0.id, $0.name) }, entityType: "カテゴリ")
        let supplierIDs = try validateNamedCatalogItems(payload.suppliers.map { ($0.id, $0.name) }, entityType: "仕入先")
        let decodedPhotos = try validatePhotos(payload.photos)
        let ingredientIDs = try validateIngredients(payload.ingredients, supplierIDs: supplierIDs)
        let recipeBaseUnits = try validateRecipes(
            payload.recipes,
            categoryIDs: categoryIDs,
            photoIDs: Set(decodedPhotos.keys),
            ingredientIDs: ingredientIDs
        )
        let (menuPlanIDs, menuPlanItemIDs) = try validateMenuPlans(payload.menuPlans, recipeBaseUnits: recipeBaseUnits)

        let index = ReferenceIndex(
            categoryIDs: categoryIDs,
            supplierIDs: supplierIDs,
            ingredientIDs: ingredientIDs,
            photoIDs: Set(decodedPhotos.keys),
            recipeBaseUnits: recipeBaseUnits,
            menuPlanIDs: menuPlanIDs,
            menuPlanItemIDs: menuPlanItemIDs
        )

        try validateMenuTemplates(payload.menuTemplates, recipeBaseUnits: recipeBaseUnits)
        try validateShoppingLists(payload.shoppingLists, index: index)

        let summary = BackupSummary(
            formatVersion: envelope.formatVersion,
            exportedAt: envelope.exportedAt,
            appVersion: envelope.appVersion,
            categoryCount: payload.categories.count,
            supplierCount: payload.suppliers.count,
            ingredientCount: payload.ingredients.count,
            recipeCount: payload.recipes.count,
            menuPlanCount: payload.menuPlans.count,
            menuTemplateCount: payload.menuTemplates.count,
            shoppingListCount: payload.shoppingLists.count,
            photoCount: payload.photos.count,
            totalPhotoBytes: decodedPhotos.values.reduce(0) { $0 + $1.count }
        )

        return ValidatedBackup(envelope: envelope, decodedPhotos: decodedPhotos, summary: summary)
    }
}

// MARK: - Entity Validators

private extension BackupValidator {
    static func validateNamedCatalogItems(_ items: [(UUID, String)], entityType: String) throws -> Set<UUID> {
        var ids = Set<UUID>()
        for (id, name) in items {
            try insertUnique(id, into: &ids, entityType: entityType)
            try requireNonEmpty(name, entityType: entityType, id: id, field: "名前")
        }
        return ids
    }

    static func validatePhotos(_ photos: [PhotoAssetDTO]) throws -> [UUID: Data] {
        var decodedByID: [UUID: Data] = [:]
        for photo in photos {
            guard decodedByID[photo.id] == nil else {
                throw BackupValidationError.duplicateIdentifier(entityType: "写真", id: photo.id)
            }
            try validateRelativePhotoPath(photo.relativePath, photoID: photo.id)

            let mediaType = photo.mediaType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard allowedPhotoMediaTypes.contains(mediaType) else {
                throw BackupValidationError.unsupportedPhotoMediaType(photoID: photo.id, mediaType: photo.mediaType)
            }

            let sanitizedBase64 = photo.base64Data.components(separatedBy: .whitespacesAndNewlines).joined()
            guard !sanitizedBase64.isEmpty, let data = Data(base64Encoded: sanitizedBase64) else {
                throw BackupValidationError.invalidPhotoBase64(photoID: photo.id)
            }
            guard data.count <= BackupConstants.maxPhotoBytes else {
                throw BackupValidationError.photoTooLarge(
                    photoID: photo.id, actualBytes: data.count, maxBytes: BackupConstants.maxPhotoBytes
                )
            }
            guard !data.isEmpty, data.count == photo.byteCount else {
                throw BackupValidationError.photoByteCountMismatch(
                    photoID: photo.id, declared: photo.byteCount, actual: data.count
                )
            }
            guard hasValidImageHeader(data) else {
                throw BackupValidationError.invalidPhotoHeader(photoID: photo.id)
            }

            let actualChecksum = sha256Hex(data)
            let expectedChecksum = photo.checksumSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard actualChecksum == expectedChecksum else {
                throw BackupValidationError.photoChecksumMismatch(
                    photoID: photo.id, expected: expectedChecksum, actual: actualChecksum
                )
            }
            decodedByID[photo.id] = data
        }
        return decodedByID
    }

    static func validateIngredients(_ ingredients: [IngredientDTO], supplierIDs: Set<UUID>) throws -> Set<UUID> {
        var ids = Set<UUID>()
        for ingredient in ingredients {
            try insertUnique(ingredient.id, into: &ids, entityType: "食材")
            try requireNonEmpty(ingredient.name, entityType: "食材", id: ingredient.id, field: "名前")
            let defaultUnit = try requireMeasurementUnit(ingredient.defaultUnitRaw, entityType: "食材", id: ingredient.id)
            try requireOptionalRef(
                ingredient.defaultSupplierID,
                in: supplierIDs,
                source: ("食材", ingredient.id),
                targetEntity: "仕入先"
            )
            try validateOptionalPack(
                quantityRaw: ingredient.purchasePackQuantity,
                unitRaw: ingredient.purchasePackUnitRaw,
                referenceUnit: defaultUnit,
                entityType: "食材",
                id: ingredient.id
            )
        }
        return ids
    }

    static func validateRecipes(
        _ recipes: [RecipeDTO],
        categoryIDs: Set<UUID>,
        photoIDs: Set<UUID>,
        ingredientIDs: Set<UUID>
    ) throws -> [UUID: RecipeBaseUnit] {
        var baseUnits: [UUID: RecipeBaseUnit] = [:]
        var rowIDs = Set<UUID>()
        var stepIDs = Set<UUID>()

        for recipe in recipes {
            guard baseUnits[recipe.id] == nil else {
                throw BackupValidationError.duplicateIdentifier(entityType: "レシピ", id: recipe.id)
            }
            try requireNonEmpty(recipe.name, entityType: "レシピ", id: recipe.id, field: "料理名")
            try requireOptionalRef(recipe.categoryID, in: categoryIDs, source: ("レシピ", recipe.id), targetEntity: "カテゴリ")
            try requireOptionalRef(recipe.photoID, in: photoIDs, source: ("レシピ", recipe.id), targetEntity: "写真")
            _ = try parsePositiveDecimal(recipe.baseQuantity, entityType: "レシピ", id: recipe.id, field: "基本量")
            baseUnits[recipe.id] = try requireRecipeBaseUnit(recipe.baseUnitRaw, entityType: "レシピ", id: recipe.id)

            for row in recipe.ingredients {
                try validateRecipeIngredient(row, expectedRecipeID: recipe.id, ingredientIDs: ingredientIDs, seenIDs: &rowIDs)
            }
            for step in recipe.steps {
                try insertUnique(step.id, into: &stepIDs, entityType: "調理手順")
                try requireParent(actual: step.recipeID, expected: recipe.id, childEntity: "調理手順", childID: step.id)
            }
        }
        return baseUnits
    }

    static func validateRecipeIngredient(
        _ row: RecipeIngredientDTO,
        expectedRecipeID: UUID,
        ingredientIDs: Set<UUID>,
        seenIDs: inout Set<UUID>
    ) throws {
        try insertUnique(row.id, into: &seenIDs, entityType: "レシピ材料")
        try requireParent(actual: row.recipeID, expected: expectedRecipeID, childEntity: "レシピ材料", childID: row.id)
        try requireRef(row.ingredientID, in: ingredientIDs, source: ("レシピ材料", row.id), targetEntity: "食材")
        let kind = try requireAmountKind(row.amountKindRaw, entityType: "レシピ材料", id: row.id)
        _ = try requireMeasurementUnit(row.unitRaw, entityType: "レシピ材料", id: row.id)

        switch kind {
        case .quantified:
            guard let qty = row.quantity else {
                throw BackupValidationError.emptyRequiredField(entityType: "レシピ材料", id: row.id, field: "分量")
            }
            _ = try parsePositiveDecimal(qty, entityType: "レシピ材料", id: row.id, field: "分量")
        case .qualitative:
            guard let qualRaw = row.qualitativeRaw else {
                throw BackupValidationError.emptyRequiredField(entityType: "レシピ材料", id: row.id, field: "分量表記")
            }
            try requireQualitative(qualRaw, entityType: "レシピ材料", id: row.id)
        }
    }

    static func validateMenuPlans(
        _ menuPlans: [MenuPlanDTO],
        recipeBaseUnits: [UUID: RecipeBaseUnit]
    ) throws -> (Set<UUID>, Set<UUID>) {
        var planIDs = Set<UUID>()
        var itemIDs = Set<UUID>()

        for plan in menuPlans {
            try insertUnique(plan.id, into: &planIDs, entityType: "営業日メニュー")
            try requireBusinessDate(plan.businessDateKey, entityType: "営業日メニュー", id: plan.id)

            for item in plan.items {
                try insertUnique(item.id, into: &itemIDs, entityType: "メニュー項目")
                try requireParent(actual: item.menuPlanID, expected: plan.id, childEntity: "メニュー項目", childID: item.id)
                try requireNonEmpty(item.recipeNameSnapshot, entityType: "メニュー項目", id: item.id, field: "料理名")
                _ = try parsePositiveDecimal(item.targetQuantity, entityType: "メニュー項目", id: item.id, field: "仕込み量")
                let targetUnit = try requireRecipeBaseUnit(item.targetUnitRaw, entityType: "メニュー項目", id: item.id)

                if let recipeID = item.recipeID {
                    try requireCompatibleRecipeTarget(
                        recipeID: recipeID,
                        targetUnit: targetUnit,
                        recipeBaseUnits: recipeBaseUnits,
                        entityType: "メニュー項目",
                        id: item.id
                    )
                }
            }
        }
        return (planIDs, itemIDs)
    }

    static func validateMenuTemplates(
        _ templates: [MenuTemplateDTO],
        recipeBaseUnits: [UUID: RecipeBaseUnit]
    ) throws {
        var templateIDs = Set<UUID>()
        var itemIDs = Set<UUID>()

        for template in templates {
            try insertUnique(template.id, into: &templateIDs, entityType: "メニューセット")
            try requireNonEmpty(template.name, entityType: "メニューセット", id: template.id, field: "名前")

            for item in template.items {
                try insertUnique(item.id, into: &itemIDs, entityType: "メニューセット項目")
                try requireParent(actual: item.templateID, expected: template.id, childEntity: "メニューセット項目", childID: item.id)
                _ = try parsePositiveDecimal(item.targetQuantity, entityType: "メニューセット項目", id: item.id, field: "仕込み量")
                let targetUnit = try requireRecipeBaseUnit(item.targetUnitRaw, entityType: "メニューセット項目", id: item.id)
                try requireCompatibleRecipeTarget(
                    recipeID: item.recipeID,
                    targetUnit: targetUnit,
                    recipeBaseUnits: recipeBaseUnits,
                    entityType: "メニューセット項目",
                    id: item.id
                )
            }
        }
    }

    static func validateShoppingLists(_ lists: [ShoppingListDTO], index: ReferenceIndex) throws {
        var listIDs = Set<UUID>()
        var itemIDs = Set<UUID>()
        var contributionIDs = Set<UUID>()

        for list in lists {
            try insertUnique(list.id, into: &listIDs, entityType: "買い物リスト")
            try requireRef(list.menuPlanID, in: index.menuPlanIDs, source: ("買い物リスト", list.id), targetEntity: "営業日メニュー")
            try requireBusinessDate(list.businessDateKey, entityType: "買い物リスト", id: list.id)

            for item in list.items {
                try validateShoppingItem(
                    item,
                    expectedListID: list.id,
                    index: index,
                    seenItemIDs: &itemIDs,
                    seenContributionIDs: &contributionIDs
                )
            }
        }
    }

    static func validateShoppingItem(
        _ item: ShoppingItemDTO,
        expectedListID: UUID,
        index: ReferenceIndex,
        seenItemIDs: inout Set<UUID>,
        seenContributionIDs: inout Set<UUID>
    ) throws {
        try insertUnique(item.id, into: &seenItemIDs, entityType: "買い物項目")
        try requireParent(actual: item.listID, expected: expectedListID, childEntity: "買い物項目", childID: item.id)
        try requireNonEmpty(item.nameSnapshot, entityType: "買い物項目", id: item.id, field: "品名")
        try requireOptionalRef(item.ingredientID, in: index.ingredientIDs, source: ("買い物項目", item.id), targetEntity: "食材")
        try requireOptionalRef(item.supplierID, in: index.supplierIDs, source: ("買い物項目", item.id), targetEntity: "仕入先")

        let kind = try requireAmountKind(item.amountKindRaw, entityType: "買い物項目", id: item.id)
        let baseUnit = try requireMeasurementUnit(item.baseUnitRaw, entityType: "買い物項目", id: item.id)
        let displayUnit = try requireMeasurementUnit(item.displayUnitRaw, entityType: "買い物項目", id: item.id)
        guard baseUnit.isCompatible(with: displayUnit) else {
            throw BackupValidationError.incompatibleUnits(
                entityType: "買い物項目", id: item.id, detail: "\(baseUnit.displayName) と \(displayUnit.displayName)"
            )
        }
        guard ShoppingItemSourceKind(rawValue: item.sourceKindRaw) != nil else {
            throw BackupValidationError.invalidEnumValue(
                entityType: "買い物項目", id: item.id, field: "追加元種別", rawValue: item.sourceKindRaw
            )
        }
        if kind == .qualitative {
            try requireQualitative(item.qualitativeRaw ?? "", entityType: "買い物項目", id: item.id)
        }

        try validateShoppingItemQuantities(item, baseUnit: baseUnit)
        for contribution in item.contributions {
            try validateShoppingContribution(
                contribution, expectedShoppingItemID: item.id,
                menuPlanItemIDs: index.menuPlanItemIDs, seenIDs: &seenContributionIDs
            )
        }
    }

    static func validateShoppingItemQuantities(_ item: ShoppingItemDTO, baseUnit: MeasurementUnit) throws {
        _ = try parseNonNegativeDecimal(item.requiredQuantity, entityType: "買い物項目", id: item.id, field: "必要量")
        _ = try parseNonNegativeDecimal(item.onHandQuantity, entityType: "買い物項目", id: item.id, field: "手持ち量")
        _ = try parseNonNegativeDecimal(item.purchasedQuantity, entityType: "買い物項目", id: item.id, field: "購入済み量")
        _ = try parseNonNegativeDecimal(item.lastCheckedIncrement, entityType: "買い物項目", id: item.id, field: "チェック増分")
        if let overrideRaw = item.purchaseOverride {
            _ = try parseNonNegativeDecimal(overrideRaw, entityType: "買い物項目", id: item.id, field: "購入上書き量")
        }
        try validateOptionalPack(
            quantityRaw: item.packQuantitySnapshot, unitRaw: item.packUnitRawSnapshot,
            referenceUnit: baseUnit, entityType: "買い物項目", id: item.id
        )
    }

    static func validateShoppingContribution(
        _ contribution: ShoppingContributionDTO,
        expectedShoppingItemID: UUID,
        menuPlanItemIDs: Set<UUID>,
        seenIDs: inout Set<UUID>
    ) throws {
        try insertUnique(contribution.id, into: &seenIDs, entityType: "買い物内訳")
        try requireParent(
            actual: contribution.shoppingItemID, expected: expectedShoppingItemID,
            childEntity: "買い物内訳", childID: contribution.id
        )
        try requireRef(
            contribution.menuPlanItemID, in: menuPlanItemIDs,
            source: ("買い物内訳", contribution.id), targetEntity: "メニュー項目"
        )
        _ = try requireMeasurementUnit(contribution.originalUnitRaw, entityType: "買い物内訳", id: contribution.id)
        _ = try requireMeasurementUnit(contribution.normalizedUnitRaw, entityType: "買い物内訳", id: contribution.id)
        if let originalQty = contribution.originalQuantity {
            _ = try parseNonNegativeDecimal(originalQty, entityType: "買い物内訳", id: contribution.id, field: "元分量")
        }
        if let normalizedQty = contribution.normalizedQuantity {
            _ = try parseNonNegativeDecimal(normalizedQty, entityType: "買い物内訳", id: contribution.id, field: "基準換算量")
        }
        if let qualRaw = contribution.qualitativeRaw {
            try requireQualitative(qualRaw, entityType: "買い物内訳", id: contribution.id)
        }
    }
}

// MARK: - Primitive Validators

private extension BackupValidator {
    static func insertUnique(_ id: UUID, into set: inout Set<UUID>, entityType: String) throws {
        guard set.insert(id).inserted else {
            throw BackupValidationError.duplicateIdentifier(entityType: entityType, id: id)
        }
    }

    static func requireNonEmpty(_ value: String, entityType: String, id: UUID, field: String) throws {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw BackupValidationError.emptyRequiredField(entityType: entityType, id: id, field: field)
        }
    }

    static func requireParent(actual: UUID, expected: UUID, childEntity: String, childID: UUID) throws {
        guard actual == expected else {
            throw BackupValidationError.parentMismatch(
                childEntity: childEntity, childID: childID, expectedParentID: expected, actualParentID: actual
            )
        }
    }

    static func requireRef(
        _ targetID: UUID,
        in set: Set<UUID>,
        source: (entity: String, id: UUID),
        targetEntity: String
    ) throws {
        guard set.contains(targetID) else {
            throw BackupValidationError.danglingReference(
                sourceEntity: source.entity, sourceID: source.id, targetEntity: targetEntity, targetID: targetID
            )
        }
    }

    static func requireOptionalRef(
        _ targetID: UUID?,
        in set: Set<UUID>,
        source: (entity: String, id: UUID),
        targetEntity: String
    ) throws {
        if let targetID { try requireRef(targetID, in: set, source: source, targetEntity: targetEntity) }
    }

    static func requireBusinessDate(_ key: String, entityType: String, id: UUID) throws {
        guard BusinessDate(key: key) != nil else {
            throw BackupValidationError.invalidBusinessDate(entityType: entityType, id: id, key: key)
        }
    }

    static func requireMeasurementUnit(_ raw: String, entityType: String, id: UUID) throws -> MeasurementUnit {
        guard let unit = MeasurementUnit(rawValue: raw) else {
            throw BackupValidationError.invalidUnit(entityType: entityType, id: id, rawValue: raw)
        }
        return unit
    }

    static func requireRecipeBaseUnit(_ raw: String, entityType: String, id: UUID) throws -> RecipeBaseUnit {
        guard let unit = RecipeBaseUnit(rawValue: raw) else {
            throw BackupValidationError.invalidUnit(entityType: entityType, id: id, rawValue: raw)
        }
        return unit
    }

    static func requireAmountKind(_ raw: String, entityType: String, id: UUID) throws -> AmountKind {
        guard let kind = AmountKind(rawValue: raw) else {
            throw BackupValidationError.invalidEnumValue(entityType: entityType, id: id, field: "分量種別", rawValue: raw)
        }
        return kind
    }

    static func requireQualitative(_ raw: String, entityType: String, id: UUID) throws {
        guard QualitativeAmount(rawValue: raw) != nil else {
            throw BackupValidationError.invalidEnumValue(entityType: entityType, id: id, field: "分量表記", rawValue: raw)
        }
    }

    static func requireCompatibleRecipeTarget(
        recipeID: UUID,
        targetUnit: RecipeBaseUnit,
        recipeBaseUnits: [UUID: RecipeBaseUnit],
        entityType: String,
        id: UUID
    ) throws {
        guard let recipeBaseUnit = recipeBaseUnits[recipeID] else {
            throw BackupValidationError.danglingReference(
                sourceEntity: entityType, sourceID: id, targetEntity: "レシピ", targetID: recipeID
            )
        }
        guard recipeBaseUnit.isCompatible(with: targetUnit) else {
            throw BackupValidationError.incompatibleUnits(
                entityType: entityType, id: id, detail: "\(recipeBaseUnit.displayName) と \(targetUnit.displayName)"
            )
        }
    }

    static func parsePositiveDecimal(_ raw: String, entityType: String, id: UUID, field: String) throws -> Decimal {
        guard let value = BackupDecimalCodec.decode(raw) else {
            throw BackupValidationError.invalidDecimal(entityType: entityType, id: id, field: field, rawValue: raw)
        }
        guard value > .zero else {
            throw BackupValidationError.nonPositiveQuantity(entityType: entityType, id: id, field: field)
        }
        return value
    }

    static func parseNonNegativeDecimal(_ raw: String, entityType: String, id: UUID, field: String) throws -> Decimal {
        guard let value = BackupDecimalCodec.decode(raw) else {
            throw BackupValidationError.invalidDecimal(entityType: entityType, id: id, field: field, rawValue: raw)
        }
        guard value >= .zero else {
            throw BackupValidationError.negativeQuantity(entityType: entityType, id: id, field: field)
        }
        return value
    }

    static func validateOptionalPack(
        quantityRaw: String?,
        unitRaw: String?,
        referenceUnit: MeasurementUnit,
        entityType: String,
        id: UUID
    ) throws {
        if quantityRaw == nil && unitRaw == nil { return }
        guard let quantityRaw else {
            throw BackupValidationError.emptyRequiredField(entityType: entityType, id: id, field: "購入パック容量")
        }
        _ = try parsePositiveDecimal(quantityRaw, entityType: entityType, id: id, field: "購入パック容量")
        let packUnit = try unitRaw.map { try requireMeasurementUnit($0, entityType: entityType, id: id) } ?? referenceUnit
        guard referenceUnit.isCompatible(with: packUnit) else {
            throw BackupValidationError.incompatibleUnits(
                entityType: entityType,
                id: id,
                detail: "\(referenceUnit.displayName) と \(packUnit.displayName)"
            )
        }
    }

    static func validateRelativePhotoPath(_ relativePath: String, photoID: UUID) throws {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("\\"), !trimmed.contains("\0") else {
            throw BackupValidationError.invalidPhotoPath(photoID: photoID, relativePath: relativePath)
        }
        let components = trimmed.split(whereSeparator: { $0 == "/" || $0 == "\\" })
        guard !components.isEmpty, !components.contains("..") else {
            throw BackupValidationError.invalidPhotoPath(photoID: photoID, relativePath: relativePath)
        }
    }

    static func hasValidImageHeader(_ data: Data) -> Bool {
        let bytes = Array(data.prefix(12))
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF { return true }
        if bytes.count >= 8, bytes[0...7] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] { return true }
        if bytes.count >= 8, bytes[4...7] == [0x66, 0x74, 0x79, 0x70] { return true }
        if bytes.count >= 12,
           bytes[0...3] == [0x52, 0x49, 0x46, 0x46],
           bytes[8...11] == [0x57, 0x45, 0x42, 0x50] {
            return true
        }
        return false
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

import Foundation

/// Errors thrown during recipe scaling and shopping list aggregation.
public enum CalculationError: LocalizedError, Equatable, Sendable {
    case nonPositiveBaseQuantity(Decimal)
    case nonPositiveTargetQuantity(Decimal)
    case nonPositiveIngredientQuantity(ingredientName: String, quantity: Decimal)
    case missingIngredientQuantity(ingredientName: String)
    case missingQualitativeAmount(ingredientName: String)
    case incompatibleBaseUnit(recipeBaseUnit: RecipeBaseUnit, targetUnit: RecipeBaseUnit)
    case nonPositivePackSize(Decimal)

    public var errorDescription: String? {
        switch self {
        case .nonPositiveBaseQuantity:
            return "レシピの基本量が0以下になっているため計算できません。"
        case .nonPositiveTargetQuantity:
            return "仕込み量が0以下になっているため計算できません。"
        case .nonPositiveIngredientQuantity(let name, _):
            return "食材「\(name)」の分量が0以下になっているため計算できません。"
        case .missingIngredientQuantity(let name):
            return "食材「\(name)」の分量が未入力のため計算できません。"
        case .missingQualitativeAmount(let name):
            return "食材「\(name)」の分量表記が未設定のため計算できません。"
        case .incompatibleBaseUnit(let recipeBaseUnit, let targetUnit):
            return "基本単位（\(recipeBaseUnit.displayName)）と仕込み単位（\(targetUnit.displayName)）は換算できません。"
        case .nonPositivePackSize:
            return "購入パックの容量は0より大きい数値である必要があります。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .nonPositiveBaseQuantity:
            return "レシピの基本量を0より大きい数値に修正してください。"
        case .nonPositiveTargetQuantity:
            return "営業日メニューの仕込み量を0より大きい数値に修正してください。"
        case .nonPositiveIngredientQuantity, .missingIngredientQuantity:
            return "レシピの材料分量を正の数値に修正するか、適量・少々へ切り替えてください。"
        case .missingQualitativeAmount:
            return "レシピの材料に「適量」「少々」「お好みで」のいずれかを設定してください。"
        case .incompatibleBaseUnit(let recipeBaseUnit, _):
            return "メニューの仕込み単位を「\(recipeBaseUnit.displayName)」と同じ単位グループへ変更してください。"
        case .nonPositivePackSize:
            return "食材マスターの購入パック容量を見直してください。"
        }
    }
}

/// Origin classification of a row in a shopping list.
public enum ShoppingItemSourceKind: String, Codable, Hashable, Sendable {
    case recipe
    case manual
    case retainedPurchased
}

/// Pure Swift snapshot of ingredient master metadata needed for aggregation.
public struct IngredientMetadataInput: Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let defaultUnit: MeasurementUnit
    public let defaultSupplierID: UUID?
    public let purchasePackQuantity: Decimal?
    public let purchasePackUnit: MeasurementUnit?
    public let isStaple: Bool

    public init(
        id: UUID,
        name: String,
        defaultUnit: MeasurementUnit,
        defaultSupplierID: UUID? = nil,
        purchasePackQuantity: Decimal? = nil,
        purchasePackUnit: MeasurementUnit? = nil,
        isStaple: Bool = false
    ) {
        self.id = id
        self.name = name
        self.defaultUnit = defaultUnit
        self.defaultSupplierID = defaultSupplierID
        self.purchasePackQuantity = purchasePackQuantity
        self.purchasePackUnit = purchasePackUnit
        self.isStaple = isStaple
    }
}

/// Pure Swift snapshot of a single ingredient row within a recipe.
public struct RecipeIngredientInput: Hashable, Sendable {
    public let id: UUID
    public let ingredientID: UUID
    public let amountKind: AmountKind
    public let quantity: Decimal?
    public let unit: MeasurementUnit
    public let qualitative: QualitativeAmount?
    public let note: String
    public let isOptional: Bool

    public init(
        id: UUID = UUID(),
        ingredientID: UUID,
        amountKind: AmountKind = .quantified,
        quantity: Decimal? = nil,
        unit: MeasurementUnit = .gram,
        qualitative: QualitativeAmount? = nil,
        note: String = "",
        isOptional: Bool = false
    ) {
        self.id = id
        self.ingredientID = ingredientID
        self.amountKind = amountKind
        self.quantity = quantity
        self.unit = unit
        self.qualitative = qualitative
        self.note = note
        self.isOptional = isOptional
    }
}

/// Pure Swift snapshot of a single scheduled menu entry and its recipe ingredients.
public struct MenuRecipeInput: Hashable, Sendable {
    public let menuPlanItemID: UUID
    public let recipeID: UUID
    public let recipeName: String
    public let baseQuantity: Decimal
    public let baseUnit: RecipeBaseUnit
    public let targetQuantity: Decimal
    public let targetUnit: RecipeBaseUnit
    public let ingredients: [RecipeIngredientInput]

    public init(
        menuPlanItemID: UUID = UUID(),
        recipeID: UUID,
        recipeName: String,
        baseQuantity: Decimal,
        baseUnit: RecipeBaseUnit,
        targetQuantity: Decimal,
        targetUnit: RecipeBaseUnit,
        ingredients: [RecipeIngredientInput]
    ) {
        self.menuPlanItemID = menuPlanItemID
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.baseQuantity = baseQuantity
        self.baseUnit = baseUnit
        self.targetQuantity = targetQuantity
        self.targetUnit = targetUnit
        self.ingredients = ingredients
    }
}

/// Pure Swift input bundle for aggregating a business day's shopping list.
public struct AggregationInput: Hashable, Sendable {
    public let businessDate: BusinessDate
    public let menuRecipes: [MenuRecipeInput]
    public let ingredientsByID: [UUID: IngredientMetadataInput]
    public let defaultExcludeStaples: Bool

    public init(
        businessDate: BusinessDate,
        menuRecipes: [MenuRecipeInput],
        ingredientsByID: [UUID: IngredientMetadataInput],
        defaultExcludeStaples: Bool = false
    ) {
        self.businessDate = businessDate
        self.menuRecipes = menuRecipes
        self.ingredientsByID = ingredientsByID
        self.defaultExcludeStaples = defaultExcludeStaples
    }
}

/// Breakdown entry explaining how one recipe contributes to a computed shopping item.
public struct ComputedContribution: Equatable, Hashable, Sendable {
    public let menuPlanItemID: UUID
    public let recipeID: UUID
    public let recipeName: String
    public let originalQuantity: Decimal?
    public let originalUnit: MeasurementUnit
    public let scaledOriginalQuantity: Decimal?
    public let normalizedQuantity: Decimal?
    public let normalizedUnit: MeasurementUnit
    public let qualitative: QualitativeAmount?
    public let note: String
    public let isOptional: Bool

    public init(
        menuPlanItemID: UUID,
        recipeID: UUID,
        recipeName: String,
        originalQuantity: Decimal?,
        originalUnit: MeasurementUnit,
        scaledOriginalQuantity: Decimal?,
        normalizedQuantity: Decimal?,
        normalizedUnit: MeasurementUnit,
        qualitative: QualitativeAmount?,
        note: String = "",
        isOptional: Bool = false
    ) {
        self.menuPlanItemID = menuPlanItemID
        self.recipeID = recipeID
        self.recipeName = recipeName
        self.originalQuantity = originalQuantity
        self.originalUnit = originalUnit
        self.scaledOriginalQuantity = scaledOriginalQuantity
        self.normalizedQuantity = normalizedQuantity
        self.normalizedUnit = normalizedUnit
        self.qualitative = qualitative
        self.note = note
        self.isOptional = isOptional
    }
}

/// Aggregated shopping requirement for one `(ingredientID, unitGroup)` or qualitative bucket.
public struct ComputedShoppingItem: Equatable, Hashable, Sendable {
    public let aggregationKey: String
    public let ingredientID: UUID
    public let name: String
    public let amountKind: AmountKind
    public let unitGroup: UnitGroup?
    public let baseUnit: MeasurementUnit
    public let qualitative: QualitativeAmount?
    public let requiredBaseQuantity: Decimal
    public let defaultSupplierID: UUID?
    public let packQuantity: Decimal?
    public let packUnit: MeasurementUnit?
    public let isStaple: Bool
    public let defaultExcludedAsStaple: Bool
    public let contributions: [ComputedContribution]

    public init(
        aggregationKey: String,
        ingredientID: UUID,
        name: String,
        amountKind: AmountKind,
        unitGroup: UnitGroup?,
        baseUnit: MeasurementUnit,
        qualitative: QualitativeAmount?,
        requiredBaseQuantity: Decimal,
        defaultSupplierID: UUID?,
        packQuantity: Decimal?,
        packUnit: MeasurementUnit?,
        isStaple: Bool,
        defaultExcludedAsStaple: Bool,
        contributions: [ComputedContribution]
    ) {
        self.aggregationKey = aggregationKey
        self.ingredientID = ingredientID
        self.name = name
        self.amountKind = amountKind
        self.unitGroup = unitGroup
        self.baseUnit = baseUnit
        self.qualitative = qualitative
        self.requiredBaseQuantity = requiredBaseQuantity
        self.defaultSupplierID = defaultSupplierID
        self.packQuantity = packQuantity
        self.packUnit = packUnit
        self.isStaple = isStaple
        self.defaultExcludedAsStaple = defaultExcludedAsStaple
        self.contributions = contributions
    }
}

/// Complete output of `ShoppingCalculator.aggregate(_:)`.
public struct AggregationResult: Equatable, Sendable {
    public let items: [ComputedShoppingItem]
    public let emptyRecipeNames: [String]
    public let fingerprint: String

    public init(
        items: [ComputedShoppingItem],
        emptyRecipeNames: [String],
        fingerprint: String
    ) {
        self.items = items
        self.emptyRecipeNames = emptyRecipeNames
        self.fingerprint = fingerprint
    }
}

/// Derived shortage, remaining, pack-rounded, and planned purchase metrics in base units.
public struct ShoppingQuantityMetrics: Equatable, Hashable, Sendable {
    public let requiredBase: Decimal
    public let onHandBase: Decimal
    public let shortageBase: Decimal
    public let purchasedBase: Decimal
    public let remainingBase: Decimal
    public let packCount: Int?
    public let packSizeBase: Decimal?
    public let packPlannedPurchaseBase: Decimal?
    public let plannedPurchaseBase: Decimal
    public let needsReview: Bool

    public init(
        requiredBase: Decimal,
        onHandBase: Decimal,
        purchasedBase: Decimal,
        shortageBase: Decimal,
        remainingBase: Decimal,
        packCount: Int?,
        packSizeBase: Decimal?,
        packPlannedPurchaseBase: Decimal?,
        plannedPurchaseBase: Decimal,
        needsReview: Bool
    ) {
        self.requiredBase = requiredBase
        self.onHandBase = onHandBase
        self.purchasedBase = purchasedBase
        self.shortageBase = shortageBase
        self.remainingBase = remainingBase
        self.packCount = packCount
        self.packSizeBase = packSizeBase
        self.packPlannedPurchaseBase = packPlannedPurchaseBase
        self.plannedPurchaseBase = plannedPurchaseBase
        self.needsReview = needsReview
    }
}

/// Resulting state after toggling a shopping item's purchased check mark.
public struct CheckToggleResult: Equatable, Hashable, Sendable {
    public let checked: Bool
    public let purchasedBase: Decimal
    public let lastCheckedIncrement: Decimal

    public init(
        checked: Bool,
        purchasedBase: Decimal,
        lastCheckedIncrement: Decimal
    ) {
        self.checked = checked
        self.purchasedBase = purchasedBase
        self.lastCheckedIncrement = lastCheckedIncrement
    }
}

/// Pure Swift snapshot of an existing persisted shopping item before recalculation.
public struct ExistingShoppingItemState: Equatable, Hashable, Sendable {
    public let id: UUID
    public let aggregationKey: String?
    public let ingredientID: UUID?
    public let name: String
    public let amountKind: AmountKind
    public let baseUnit: MeasurementUnit
    public let qualitative: QualitativeAmount?
    public let requiredBaseQuantity: Decimal
    public let onHandBaseQuantity: Decimal
    public let purchasedBaseQuantity: Decimal
    public let lastCheckedIncrement: Decimal
    public let purchaseOverrideBase: Decimal?
    public let packQuantitySnapshot: Decimal?
    public let packUnitSnapshot: MeasurementUnit?
    public let supplierID: UUID?
    public let checked: Bool
    public let excludedAsStaple: Bool
    public let needsReview: Bool
    public let sourceKind: ShoppingItemSourceKind
    public let notes: String
    public let sortOrder: Int

    public init(
        id: UUID,
        aggregationKey: String?,
        ingredientID: UUID?,
        name: String,
        amountKind: AmountKind,
        baseUnit: MeasurementUnit,
        qualitative: QualitativeAmount? = nil,
        requiredBaseQuantity: Decimal,
        onHandBaseQuantity: Decimal = .zero,
        purchasedBaseQuantity: Decimal = .zero,
        lastCheckedIncrement: Decimal = .zero,
        purchaseOverrideBase: Decimal? = nil,
        packQuantitySnapshot: Decimal? = nil,
        packUnitSnapshot: MeasurementUnit? = nil,
        supplierID: UUID? = nil,
        checked: Bool = false,
        excludedAsStaple: Bool = false,
        needsReview: Bool = false,
        sourceKind: ShoppingItemSourceKind = .recipe,
        notes: String = "",
        sortOrder: Int = 0
    ) {
        self.id = id
        self.aggregationKey = aggregationKey
        self.ingredientID = ingredientID
        self.name = name
        self.amountKind = amountKind
        self.baseUnit = baseUnit
        self.qualitative = qualitative
        self.requiredBaseQuantity = requiredBaseQuantity
        self.onHandBaseQuantity = onHandBaseQuantity
        self.purchasedBaseQuantity = purchasedBaseQuantity
        self.lastCheckedIncrement = lastCheckedIncrement
        self.purchaseOverrideBase = purchaseOverrideBase
        self.packQuantitySnapshot = packQuantitySnapshot
        self.packUnitSnapshot = packUnitSnapshot
        self.supplierID = supplierID
        self.checked = checked
        self.excludedAsStaple = excludedAsStaple
        self.needsReview = needsReview
        self.sourceKind = sourceKind
        self.notes = notes
        self.sortOrder = sortOrder
    }
}

/// Classification for a recalculation preview row.
public enum RecalculationChangeKind: String, Codable, Hashable, Sendable {
    case added
    case increased
    case decreased
    case removed
    case retainedAsPurchased
    case needsReview
}

/// A single item difference presented in the recalculation confirmation sheet.
public struct RecalculationDiffEntry: Equatable, Hashable, Sendable {
    public let aggregationKey: String
    public let name: String
    public let amountKind: AmountKind
    public let baseUnit: MeasurementUnit
    public let qualitative: QualitativeAmount?
    public let changeKind: RecalculationChangeKind
    public let previousRequiredBase: Decimal?
    public let newRequiredBase: Decimal?
    public let purchasedBase: Decimal
    public let additionalRemainingBase: Decimal
    public let willUncheck: Bool
    public let needsReview: Bool

    public init(
        aggregationKey: String,
        name: String,
        amountKind: AmountKind,
        baseUnit: MeasurementUnit,
        qualitative: QualitativeAmount?,
        changeKind: RecalculationChangeKind,
        previousRequiredBase: Decimal?,
        newRequiredBase: Decimal?,
        purchasedBase: Decimal,
        additionalRemainingBase: Decimal,
        willUncheck: Bool,
        needsReview: Bool
    ) {
        self.aggregationKey = aggregationKey
        self.name = name
        self.amountKind = amountKind
        self.baseUnit = baseUnit
        self.qualitative = qualitative
        self.changeKind = changeKind
        self.previousRequiredBase = previousRequiredBase
        self.newRequiredBase = newRequiredBase
        self.purchasedBase = purchasedBase
        self.additionalRemainingBase = additionalRemainingBase
        self.willUncheck = willUncheck
        self.needsReview = needsReview
    }
}

/// Grouped recalculation preview showing all additions, quantity deltas, removals, and items needing review.
public struct RecalculationDiff: Equatable, Sendable {
    public let added: [RecalculationDiffEntry]
    public let increased: [RecalculationDiffEntry]
    public let decreased: [RecalculationDiffEntry]
    public let removed: [RecalculationDiffEntry]
    public let retainedPurchased: [RecalculationDiffEntry]
    public let needsReview: [RecalculationDiffEntry]

    public var hasChanges: Bool {
        !(added.isEmpty
            && increased.isEmpty
            && decreased.isEmpty
            && removed.isEmpty
            && retainedPurchased.isEmpty
            && needsReview.isEmpty)
    }

    public init(
        added: [RecalculationDiffEntry] = [],
        increased: [RecalculationDiffEntry] = [],
        decreased: [RecalculationDiffEntry] = [],
        removed: [RecalculationDiffEntry] = [],
        retainedPurchased: [RecalculationDiffEntry] = [],
        needsReview: [RecalculationDiffEntry] = []
    ) {
        self.added = added
        self.increased = increased
        self.decreased = decreased
        self.removed = removed
        self.retainedPurchased = retainedPurchased
        self.needsReview = needsReview
    }
}

/// Target state of a shopping list row produced by `ShoppingCalculator.applyRecalculation`.
public struct ReconciledShoppingItem: Equatable, Hashable, Sendable {
    public let existingID: UUID?
    public let aggregationKey: String?
    public let ingredientID: UUID?
    public let name: String
    public let amountKind: AmountKind
    public let baseUnit: MeasurementUnit
    public let qualitative: QualitativeAmount?
    public let requiredBaseQuantity: Decimal
    public let onHandBaseQuantity: Decimal
    public let purchasedBaseQuantity: Decimal
    public let lastCheckedIncrement: Decimal
    public let purchaseOverrideBase: Decimal?
    public let packQuantitySnapshot: Decimal?
    public let packUnitSnapshot: MeasurementUnit?
    public let supplierID: UUID?
    public let checked: Bool
    public let excludedAsStaple: Bool
    public let needsReview: Bool
    public let sourceKind: ShoppingItemSourceKind
    public let notes: String
    public let sortOrder: Int
    public let contributions: [ComputedContribution]

    public init(
        existingID: UUID?,
        aggregationKey: String?,
        ingredientID: UUID?,
        name: String,
        amountKind: AmountKind,
        baseUnit: MeasurementUnit,
        qualitative: QualitativeAmount?,
        requiredBaseQuantity: Decimal,
        onHandBaseQuantity: Decimal,
        purchasedBaseQuantity: Decimal,
        lastCheckedIncrement: Decimal,
        purchaseOverrideBase: Decimal?,
        packQuantitySnapshot: Decimal?,
        packUnitSnapshot: MeasurementUnit?,
        supplierID: UUID?,
        checked: Bool,
        excludedAsStaple: Bool,
        needsReview: Bool,
        sourceKind: ShoppingItemSourceKind,
        notes: String,
        sortOrder: Int,
        contributions: [ComputedContribution]
    ) {
        self.existingID = existingID
        self.aggregationKey = aggregationKey
        self.ingredientID = ingredientID
        self.name = name
        self.amountKind = amountKind
        self.baseUnit = baseUnit
        self.qualitative = qualitative
        self.requiredBaseQuantity = requiredBaseQuantity
        self.onHandBaseQuantity = onHandBaseQuantity
        self.purchasedBaseQuantity = purchasedBaseQuantity
        self.lastCheckedIncrement = lastCheckedIncrement
        self.purchaseOverrideBase = purchaseOverrideBase
        self.packQuantitySnapshot = packQuantitySnapshot
        self.packUnitSnapshot = packUnitSnapshot
        self.supplierID = supplierID
        self.checked = checked
        self.excludedAsStaple = excludedAsStaple
        self.needsReview = needsReview
        self.sourceKind = sourceKind
        self.notes = notes
        self.sortOrder = sortOrder
        self.contributions = contributions
    }
}

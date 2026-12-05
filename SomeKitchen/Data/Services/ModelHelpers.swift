import Foundation

// MARK: - CategoryEntity

public extension CategoryEntity {
    var sortedRecipes: [RecipeEntity] {
        recipes.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - IngredientEntity

public extension IngredientEntity {
    var defaultUnit: MeasurementUnit {
        get { MeasurementUnit(rawValue: defaultUnitRaw) ?? .gram }
        set { defaultUnitRaw = newValue.rawValue }
    }

    var purchasePackUnit: MeasurementUnit? {
        get { purchasePackUnitRaw.flatMap { MeasurementUnit(rawValue: $0) } }
        set { purchasePackUnitRaw = newValue?.rawValue }
    }

    var searchableTexts: [String] {
        [name] + aliases
    }
}

// MARK: - RecipeEntity

public extension RecipeEntity {
    var baseUnit: RecipeBaseUnit {
        get { RecipeBaseUnit(rawValue: baseUnitRaw) ?? .serving }
        set { baseUnitRaw = newValue.rawValue }
    }

    var isArchived: Bool {
        archivedAt != nil
    }

    var sortedIngredients: [RecipeIngredientEntity] {
        ingredients.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    var sortedSteps: [RecipeStepEntity] {
        steps.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - RecipeIngredientEntity

public extension RecipeIngredientEntity {
    var amountKind: AmountKind {
        get { AmountKind(rawValue: amountKindRaw) ?? .quantified }
        set { amountKindRaw = newValue.rawValue }
    }

    var unit: MeasurementUnit {
        get { MeasurementUnit(rawValue: unitRaw) ?? .gram }
        set { unitRaw = newValue.rawValue }
    }

    var qualitative: QualitativeAmount? {
        get { qualitativeRaw.flatMap { QualitativeAmount(rawValue: $0) } }
        set { qualitativeRaw = newValue?.rawValue }
    }
}

// MARK: - MenuPlanEntity

public extension MenuPlanEntity {
    var businessDate: BusinessDate {
        get { BusinessDate(key: businessDateKey) ?? .today() }
        set { businessDateKey = newValue.key }
    }

    var sortedItems: [MenuPlanItemEntity] {
        items.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    var activeShoppingList: ShoppingListEntity? {
        shoppingLists
            .filter { $0.isActive }
            .max { lhs, rhs in
                if lhs.generatedAt != rhs.generatedAt {
                    return lhs.generatedAt < rhs.generatedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }
}

// MARK: - MenuPlanItemEntity

public extension MenuPlanItemEntity {
    var targetUnit: RecipeBaseUnit {
        get { RecipeBaseUnit(rawValue: targetUnitRaw) ?? .serving }
        set { targetUnitRaw = newValue.rawValue }
    }
}

// MARK: - MenuTemplateEntity

public extension MenuTemplateEntity {
    var sortedItems: [MenuTemplateItemEntity] {
        items.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - MenuTemplateItemEntity

public extension MenuTemplateItemEntity {
    var targetUnit: RecipeBaseUnit {
        get { RecipeBaseUnit(rawValue: targetUnitRaw) ?? .serving }
        set { targetUnitRaw = newValue.rawValue }
    }
}

// MARK: - ShoppingListEntity

public extension ShoppingListEntity {
    var businessDate: BusinessDate {
        get { BusinessDate(key: businessDateKey) ?? .today() }
        set { businessDateKey = newValue.key }
    }

    var isActive: Bool {
        statusRaw == "active"
    }

    var sortedItems: [ShoppingItemEntity] {
        items.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - ShoppingItemEntity

public extension ShoppingItemEntity {
    var amountKind: AmountKind {
        get { AmountKind(rawValue: amountKindRaw) ?? .quantified }
        set { amountKindRaw = newValue.rawValue }
    }

    var baseUnit: MeasurementUnit {
        get { MeasurementUnit(rawValue: baseUnitRaw) ?? .gram }
        set { baseUnitRaw = newValue.rawValue }
    }

    var displayUnit: MeasurementUnit {
        get { MeasurementUnit(rawValue: displayUnitRaw) ?? baseUnit }
        set { displayUnitRaw = newValue.rawValue }
    }

    var qualitative: QualitativeAmount? {
        get { qualitativeRaw.flatMap { QualitativeAmount(rawValue: $0) } }
        set { qualitativeRaw = newValue?.rawValue }
    }

    var packUnitSnapshot: MeasurementUnit? {
        get { packUnitRawSnapshot.flatMap { MeasurementUnit(rawValue: $0) } }
        set { packUnitRawSnapshot = newValue?.rawValue }
    }

    var sourceKind: ShoppingItemSourceKind {
        get { ShoppingItemSourceKind(rawValue: sourceKindRaw) ?? .recipe }
        set { sourceKindRaw = newValue.rawValue }
    }

    var sortedContributions: [ShoppingContributionEntity] {
        contributions.sorted { lhs, rhs in
            let nameOrder = lhs.recipeNameSnapshot.localizedStandardCompare(rhs.recipeNameSnapshot)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

// MARK: - ShoppingContributionEntity

public extension ShoppingContributionEntity {
    var originalUnit: MeasurementUnit {
        get { MeasurementUnit(rawValue: originalUnitRaw) ?? .gram }
        set { originalUnitRaw = newValue.rawValue }
    }

    var normalizedUnit: MeasurementUnit {
        get { MeasurementUnit(rawValue: normalizedUnitRaw) ?? .gram }
        set { normalizedUnitRaw = newValue.rawValue }
    }

    var qualitative: QualitativeAmount? {
        get { qualitativeRaw.flatMap { QualitativeAmount(rawValue: $0) } }
        set { qualitativeRaw = newValue?.rawValue }
    }
}

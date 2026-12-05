import Foundation
import SwiftData

@MainActor
public final class ShoppingListService {
    public let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Aggregation Input & Staleness Detection

    public func buildAggregationInput(for plan: MenuPlanEntity) throws -> AggregationInput {
        try buildAggregationInput(
            for: plan,
            defaultExcludeStaples: plan.activeShoppingList?.defaultExcludeStaples ?? false
        )
    }

    private func buildAggregationInput(
        for plan: MenuPlanEntity,
        defaultExcludeStaples excludeStaples: Bool
    ) throws -> AggregationInput {
        let allRecipes = try context.fetch(FetchDescriptor<RecipeEntity>())
        let recipesByID = Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0) })

        let allIngredients = try context.fetch(FetchDescriptor<IngredientEntity>())
        let ingredientsByID: [UUID: IngredientMetadataInput] = Dictionary(
            uniqueKeysWithValues: allIngredients.map { ingredient in
                (
                    ingredient.id,
                    IngredientMetadataInput(
                        id: ingredient.id,
                        name: ingredient.name,
                        defaultUnit: ingredient.defaultUnit,
                        defaultSupplierID: ingredient.defaultSupplier?.id,
                        purchasePackQuantity: ingredient.purchasePackQuantity,
                        purchasePackUnit: ingredient.purchasePackUnit,
                        isStaple: ingredient.isStaple
                    )
                )
            }
        )

        let menuRecipes: [MenuRecipeInput] = plan.sortedItems.map { menuItem in
            if let recipeID = menuItem.recipeID, let recipe = recipesByID[recipeID] {
                let rows: [RecipeIngredientInput] = recipe.sortedIngredients.compactMap { row in
                    guard let ingredient = row.ingredient else { return nil }
                    return RecipeIngredientInput(
                        id: row.id,
                        ingredientID: ingredient.id,
                        amountKind: row.amountKind,
                        quantity: row.quantity,
                        unit: row.unit,
                        qualitative: row.qualitative,
                        note: row.note,
                        isOptional: row.isOptional
                    )
                }
                return MenuRecipeInput(
                    menuPlanItemID: menuItem.id,
                    recipeID: recipe.id,
                    recipeName: recipe.name,
                    baseQuantity: recipe.baseQuantity,
                    baseUnit: recipe.baseUnit,
                    targetQuantity: menuItem.targetQuantity,
                    targetUnit: menuItem.targetUnit,
                    ingredients: rows
                )
            }

            return MenuRecipeInput(
                menuPlanItemID: menuItem.id,
                recipeID: menuItem.recipeID ?? menuItem.id,
                recipeName: menuItem.recipeNameSnapshot,
                baseQuantity: menuItem.targetQuantity,
                baseUnit: menuItem.targetUnit,
                targetQuantity: menuItem.targetQuantity,
                targetUnit: menuItem.targetUnit,
                ingredients: []
            )
        }

        return AggregationInput(
            businessDate: plan.businessDate,
            menuRecipes: menuRecipes,
            ingredientsByID: ingredientsByID,
            defaultExcludeStaples: excludeStaples
        )
    }

    public func currentFingerprint(for plan: MenuPlanEntity) throws -> String {
        let input = try buildAggregationInput(for: plan)
        return ShoppingCalculator.fingerprint(for: input)
    }

    public func needsRecalculation(
        list: ShoppingListEntity,
        plan: MenuPlanEntity
    ) throws -> Bool {
        let input = try buildAggregationInput(
            for: plan,
            defaultExcludeStaples: list.defaultExcludeStaples
        )
        return ShoppingCalculator.fingerprint(for: input) != list.sourceFingerprint
    }

    // MARK: - Generate, Preview & Transactional Recalculation

    public func generateOrFetchList(
        for plan: MenuPlanEntity,
        defaultExcludeStaples: Bool
    ) throws -> (list: ShoppingListEntity, emptyRecipeNames: [String]) {
        if let existing = plan.activeShoppingList {
            let input = try buildAggregationInput(
                for: plan,
                defaultExcludeStaples: existing.defaultExcludeStaples
            )
            let emptyRecipeNames = input.menuRecipes
                .filter { $0.ingredients.isEmpty }
                .map(\.recipeName)
            return (list: existing, emptyRecipeNames: emptyRecipeNames)
        }

        let input = try buildAggregationInput(
            for: plan,
            defaultExcludeStaples: defaultExcludeStaples
        )
        let result = try ShoppingCalculator.aggregate(input)
        let suppliersByID = try fetchSuppliersByID()

        let list = ShoppingListEntity(
            menuPlan: nil,
            businessDateKey: plan.businessDateKey,
            generatedAt: .now,
            sourceFingerprint: result.fingerprint,
            defaultExcludeStaples: defaultExcludeStaples,
            statusRaw: "active"
        )
        context.insert(list)
        list.menuPlan = plan

        for (index, computed) in result.items.enumerated() {
            let item = ShoppingItemEntity(
                list: nil,
                aggregationKey: computed.aggregationKey,
                ingredientID: computed.ingredientID,
                nameSnapshot: computed.name,
                amountKindRaw: computed.amountKind.rawValue,
                baseUnitRaw: computed.baseUnit.rawValue,
                displayUnitRaw: computed.baseUnit.rawValue,
                qualitativeRaw: computed.qualitative?.rawValue,
                requiredQuantity: computed.requiredBaseQuantity,
                onHandQuantity: .zero,
                purchasedQuantity: .zero,
                lastCheckedIncrement: .zero,
                purchaseOverride: nil,
                packQuantitySnapshot: computed.packQuantity,
                packUnitRawSnapshot: computed.packUnit?.rawValue,
                supplier: computed.defaultSupplierID.flatMap { suppliersByID[$0] },
                checked: false,
                excludedAsStaple: computed.defaultExcludedAsStaple,
                needsReview: false,
                sourceKindRaw: ShoppingItemSourceKind.recipe.rawValue,
                notes: "",
                sortOrder: index
            )
            context.insert(item)
            item.list = list
            attachContributions(computed.contributions, to: item)
        }

        try persistOrRollback()
        return (list: list, emptyRecipeNames: result.emptyRecipeNames)
    }

    public func previewRecalculation(
        list: ShoppingListEntity,
        plan: MenuPlanEntity
    ) throws -> RecalculationDiff {
        let input = try buildAggregationInput(
            for: plan,
            defaultExcludeStaples: list.defaultExcludeStaples
        )
        let aggregation = try ShoppingCalculator.aggregate(input)
        let existingStates = list.sortedItems.map(makeExistingState)
        return ShoppingCalculator.previewRecalculation(
            existing: existingStates,
            incoming: aggregation.items
        )
    }

    @discardableResult
    public func applyRecalculation(
        list: ShoppingListEntity,
        plan: MenuPlanEntity
    ) throws -> [String] {
        let input = try buildAggregationInput(
            for: plan,
            defaultExcludeStaples: list.defaultExcludeStaples
        )
        let aggregation = try ShoppingCalculator.aggregate(input)
        let existingStates = list.sortedItems.map(makeExistingState)
        let reconciled = ShoppingCalculator.applyRecalculation(
            existing: existingStates,
            incoming: aggregation.items
        )
        let suppliersByID = try fetchSuppliersByID()

        let existingByID = Dictionary(uniqueKeysWithValues: list.items.map { ($0.id, $0) })
        var keptIDs = Set<UUID>()

        for entry in reconciled {
            if let existingID = entry.existingID, let item = existingByID[existingID] {
                keptIDs.insert(existingID)
                applyReconciled(entry, to: item, suppliersByID: suppliersByID)
            } else {
                let created = makeShoppingItem(from: entry, list: list, suppliersByID: suppliersByID)
                keptIDs.insert(created.id)
            }
        }

        for oldItem in Array(list.items) where !keptIDs.contains(oldItem.id) {
            removeContributions(from: oldItem)
            oldItem.list = nil
            oldItem.supplier = nil
            context.delete(oldItem)
        }

        list.sourceFingerprint = aggregation.fingerprint
        list.generatedAt = .now

        try persistOrRollback()
        return aggregation.emptyRecipeNames
    }

    // MARK: - Item Interactions

    public func toggleCheck(item: ShoppingItemEntity) throws {
        let currentMetrics = metrics(for: item)
        let toggleResult = ShoppingCalculator.toggleCheck(
            currentChecked: item.checked,
            purchasedBase: item.purchasedQuantity,
            lastCheckedIncrement: item.lastCheckedIncrement,
            plannedPurchaseBase: currentMetrics.plannedPurchaseBase,
            isQualitative: item.amountKind == .qualitative
        )
        item.checked = toggleResult.checked
        item.purchasedQuantity = toggleResult.purchasedBase
        item.lastCheckedIncrement = toggleResult.lastCheckedIncrement
        item.needsReview = metrics(for: item).needsReview
        try persistOrRollback()
    }

    // swiftlint:disable:next function_parameter_count
    public func updateItemAdjustments(
        item: ShoppingItemEntity,
        onHandQuantity: Decimal,
        purchaseOverride: Decimal?,
        supplier: SupplierEntity?,
        excludedAsStaple: Bool,
        notes: String
    ) throws {
        let safeOnHand = onHandQuantity.isNaN ? .zero : max(Decimal.zero, onHandQuantity)
        let safeOverride: Decimal?
        if let purchaseOverride, !purchaseOverride.isNaN {
            safeOverride = max(Decimal.zero, purchaseOverride)
        } else {
            safeOverride = nil
        }

        item.onHandQuantity = safeOnHand
        item.purchaseOverride = safeOverride
        item.supplier = supplier
        item.excludedAsStaple = excludedAsStaple
        item.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        item.needsReview = metrics(for: item).needsReview

        try persistOrRollback()
    }

    @discardableResult
    public func addManualItem(
        to list: ShoppingListEntity,
        name: String,
        quantity: Decimal,
        unit: MeasurementUnit,
        supplier: SupplierEntity?,
        notes: String = ""
    ) throws -> ShoppingItemEntity {
        let trimmedName: String
        do {
            trimmedName = try RecipeValidator.validateNonEmptyName(name, field: "品目名")
        } catch let error as ValidationError {
            throw RepositoryError.validationFailed(error)
        }

        guard !quantity.isNaN, quantity > .zero else {
            throw RepositoryError.validationFailed(
                .nonPositiveIngredientQuantity(ingredientName: trimmedName)
            )
        }

        let nextOrder = (list.items.map(\.sortOrder).max() ?? -1) + 1
        let item = ShoppingItemEntity(
            list: nil,
            aggregationKey: nil,
            ingredientID: nil,
            nameSnapshot: trimmedName,
            amountKindRaw: AmountKind.quantified.rawValue,
            baseUnitRaw: unit.baseUnit.rawValue,
            displayUnitRaw: unit.rawValue,
            qualitativeRaw: nil,
            requiredQuantity: unit.toBase(quantity),
            onHandQuantity: .zero,
            purchasedQuantity: .zero,
            lastCheckedIncrement: .zero,
            purchaseOverride: nil,
            packQuantitySnapshot: nil,
            packUnitRawSnapshot: nil,
            supplier: supplier,
            checked: false,
            excludedAsStaple: false,
            needsReview: false,
            sourceKindRaw: ShoppingItemSourceKind.manual.rawValue,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            sortOrder: nextOrder
        )
        context.insert(item)
        item.list = list
        try persistOrRollback()
        return item
    }

    public func deleteManualItem(_ item: ShoppingItemEntity) throws {
        guard item.sourceKind == .manual else {
            throw RepositoryError.cannotDeleteNonManualShoppingItem
        }
        item.list = nil
        item.supplier = nil
        context.delete(item)
        try persistOrRollback()
    }

    public func metrics(for item: ShoppingItemEntity) -> ShoppingQuantityMetrics {
        ShoppingCalculator.computeMetrics(
            requiredBase: item.requiredQuantity,
            onHandBase: item.onHandQuantity,
            purchasedBase: item.purchasedQuantity,
            excludedAsStaple: item.excludedAsStaple,
            packQuantity: item.packQuantitySnapshot,
            packUnit: item.packUnitSnapshot,
            baseUnit: item.baseUnit,
            purchaseOverrideBase: item.purchaseOverride
        )
    }

    public func shareText(
        for list: ShoppingListEntity,
        includeChecked: Bool = false
    ) -> String {
        let shareItems: [ShareableShoppingItem] = list.sortedItems.compactMap { item in
            if item.excludedAsStaple && !item.checked {
                return nil
            }
            if item.sourceKind == .retainedPurchased && !includeChecked {
                return nil
            }

            let quantityText = formattedShareQuantity(for: item)
            return ShareableShoppingItem(
                name: item.nameSnapshot,
                supplierName: item.supplier?.name,
                supplierSortOrder: item.supplier?.sortOrder,
                quantityText: quantityText,
                checked: item.checked,
                notes: item.notes
            )
        }

        return ShoppingShareFormatter.formatText(
            businessDate: list.businessDate,
            items: shareItems,
            includeChecked: includeChecked
        )
    }
}

// MARK: - Private Helpers

private extension ShoppingListService {
    func persistOrRollback() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw RepositoryError.saveFailed(error.localizedDescription)
        }
    }

    func fetchSuppliersByID() throws -> [UUID: SupplierEntity] {
        let suppliers = try context.fetch(FetchDescriptor<SupplierEntity>())
        return Dictionary(uniqueKeysWithValues: suppliers.map { ($0.id, $0) })
    }

    func makeExistingState(from item: ShoppingItemEntity) -> ExistingShoppingItemState {
        ExistingShoppingItemState(
            id: item.id,
            aggregationKey: item.aggregationKey,
            ingredientID: item.ingredientID,
            name: item.nameSnapshot,
            amountKind: item.amountKind,
            baseUnit: item.baseUnit,
            qualitative: item.qualitative,
            requiredBaseQuantity: item.requiredQuantity,
            onHandBaseQuantity: item.onHandQuantity,
            purchasedBaseQuantity: item.purchasedQuantity,
            lastCheckedIncrement: item.lastCheckedIncrement,
            purchaseOverrideBase: item.purchaseOverride,
            packQuantitySnapshot: item.packQuantitySnapshot,
            packUnitSnapshot: item.packUnitSnapshot,
            supplierID: item.supplier?.id,
            checked: item.checked,
            excludedAsStaple: item.excludedAsStaple,
            needsReview: item.needsReview,
            sourceKind: item.sourceKind,
            notes: item.notes,
            sortOrder: item.sortOrder
        )
    }

    func applyReconciled(
        _ entry: ReconciledShoppingItem,
        to item: ShoppingItemEntity,
        suppliersByID: [UUID: SupplierEntity]
    ) {
        item.aggregationKey = entry.aggregationKey
        item.ingredientID = entry.ingredientID
        item.nameSnapshot = entry.name
        item.amountKind = entry.amountKind
        item.baseUnit = entry.baseUnit
        if entry.sourceKind != .manual {
            item.displayUnit = entry.baseUnit
        }
        item.qualitative = entry.qualitative
        item.requiredQuantity = entry.requiredBaseQuantity
        item.onHandQuantity = entry.onHandBaseQuantity
        item.purchasedQuantity = entry.purchasedBaseQuantity
        item.lastCheckedIncrement = entry.lastCheckedIncrement
        item.purchaseOverride = entry.purchaseOverrideBase
        item.packQuantitySnapshot = entry.packQuantitySnapshot
        item.packUnitSnapshot = entry.packUnitSnapshot
        item.supplier = entry.supplierID.flatMap { suppliersByID[$0] }
        item.checked = entry.checked
        item.excludedAsStaple = entry.excludedAsStaple
        item.needsReview = entry.needsReview
        item.sourceKind = entry.sourceKind
        item.notes = entry.notes
        item.sortOrder = entry.sortOrder

        removeContributions(from: item)
        attachContributions(entry.contributions, to: item)
    }

    func makeShoppingItem(
        from entry: ReconciledShoppingItem,
        list: ShoppingListEntity,
        suppliersByID: [UUID: SupplierEntity]
    ) -> ShoppingItemEntity {
        let item = ShoppingItemEntity(
            list: nil,
            aggregationKey: entry.aggregationKey,
            ingredientID: entry.ingredientID,
            nameSnapshot: entry.name,
            amountKindRaw: entry.amountKind.rawValue,
            baseUnitRaw: entry.baseUnit.rawValue,
            displayUnitRaw: entry.baseUnit.rawValue,
            qualitativeRaw: entry.qualitative?.rawValue,
            requiredQuantity: entry.requiredBaseQuantity,
            onHandQuantity: entry.onHandBaseQuantity,
            purchasedQuantity: entry.purchasedBaseQuantity,
            lastCheckedIncrement: entry.lastCheckedIncrement,
            purchaseOverride: entry.purchaseOverrideBase,
            packQuantitySnapshot: entry.packQuantitySnapshot,
            packUnitRawSnapshot: entry.packUnitSnapshot?.rawValue,
            supplier: entry.supplierID.flatMap { suppliersByID[$0] },
            checked: entry.checked,
            excludedAsStaple: entry.excludedAsStaple,
            needsReview: entry.needsReview,
            sourceKindRaw: entry.sourceKind.rawValue,
            notes: entry.notes,
            sortOrder: entry.sortOrder
        )
        context.insert(item)
        item.list = list
        attachContributions(entry.contributions, to: item)
        return item
    }

    func removeContributions(from item: ShoppingItemEntity) {
        for contribution in Array(item.contributions) {
            contribution.shoppingItem = nil
            context.delete(contribution)
        }
        item.contributions = []
    }

    func attachContributions(
        _ contributions: [ComputedContribution],
        to item: ShoppingItemEntity
    ) {
        for contrib in contributions {
            let entity = ShoppingContributionEntity(
                shoppingItem: nil,
                menuPlanItemID: contrib.menuPlanItemID,
                recipeNameSnapshot: contrib.recipeName,
                originalQuantity: contrib.scaledOriginalQuantity ?? contrib.originalQuantity,
                originalUnitRaw: contrib.originalUnit.rawValue,
                normalizedQuantity: contrib.normalizedQuantity,
                normalizedUnitRaw: contrib.normalizedUnit.rawValue,
                qualitativeRaw: contrib.qualitative?.rawValue
            )
            context.insert(entity)
            entity.shoppingItem = item
        }
    }

    func formattedShareQuantity(for item: ShoppingItemEntity) -> String {
        if item.amountKind == .qualitative {
            return item.qualitative?.displayName ?? QualitativeAmount.toTaste.displayName
        }

        let itemMetrics = metrics(for: item)
        if item.checked {
            let amount = item.purchasedQuantity > .zero ? item.purchasedQuantity : item.requiredQuantity
            return QuantityFormatter.formatBaseQuantity(amount, baseUnit: item.baseUnit)
        }

        if item.purchaseOverride == nil,
           let packCount = itemMetrics.packCount,
           packCount > 0,
           let packQty = item.packQuantitySnapshot,
           let packUnit = item.packUnitSnapshot,
           let packTotal = itemMetrics.packPlannedPurchaseBase {
            return QuantityFormatter.formatPackPurchase(
                packCount: packCount,
                packQuantity: packQty,
                packUnit: packUnit,
                totalBaseQuantity: packTotal,
                baseUnit: item.baseUnit
            )
        }

        return QuantityFormatter.formatBaseQuantity(
            itemMetrics.plannedPurchaseBase,
            baseUnit: item.baseUnit
        )
    }
}

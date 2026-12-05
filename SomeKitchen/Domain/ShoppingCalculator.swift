import CryptoKit
import Foundation

/// Pure Swift shopping list aggregation, pack rounding, check-state transition,
/// and recalculation reconciliation engine.
public enum ShoppingCalculator: Sendable {
    // MARK: - Aggregation Keys & Fingerprints

    public static func aggregationKey(
        ingredientID: UUID,
        amountKind: AmountKind,
        unitGroup: UnitGroup?,
        qualitative: QualitativeAmount?
    ) -> String {
        switch amountKind {
        case .quantified:
            return "quantified:\(ingredientID.uuidString):\(unitGroup?.rawValue ?? "unknown")"
        case .qualitative:
            let qualKey = qualitative?.rawValue ?? QualitativeAmount.toTaste.rawValue
            return "qualitative:\(ingredientID.uuidString):\(qualKey)"
        }
    }

    /// Computes a deterministic SHA-256 hex digest representing all menu, ingredient,
    /// supplier, and purchase-pack inputs so list staleness can be detected reliably.
    public static func fingerprint(for input: AggregationInput) -> String {
        var lines = ["v1|date:\(input.businessDate.key)|staples:\(input.defaultExcludeStaples)"]
        var referencedIngredientIDs = Set<UUID>()

        for menu in sortedMenusForFingerprint(input.menuRecipes) {
            lines.append([
                "menu",
                menu.menuPlanItemID.uuidString,
                menu.recipeID.uuidString,
                canonicalDecimalString(menu.baseQuantity),
                menu.baseUnit.rawValue,
                canonicalDecimalString(menu.targetQuantity),
                menu.targetUnit.rawValue
            ].joined(separator: "|"))

            for ingredient in sortedIngredientsForFingerprint(menu.ingredients) {
                referencedIngredientIDs.insert(ingredient.ingredientID)
                lines.append([
                    "ing",
                    ingredient.ingredientID.uuidString,
                    ingredient.amountKind.rawValue,
                    ingredient.quantity.map(canonicalDecimalString) ?? "",
                    ingredient.unit.rawValue,
                    ingredient.qualitative?.rawValue ?? "",
                    ingredient.isOptional ? "1" : "0"
                ].joined(separator: "|"))
            }
        }

        for ingredientID in referencedIngredientIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let meta = input.ingredientsByID[ingredientID] {
                lines.append([
                    "meta",
                    meta.id.uuidString,
                    meta.name,
                    meta.defaultUnit.rawValue,
                    meta.defaultSupplierID?.uuidString ?? "",
                    meta.purchasePackQuantity.map(canonicalDecimalString) ?? "",
                    meta.purchasePackUnit?.rawValue ?? "",
                    meta.isStaple ? "1" : "0"
                ].joined(separator: "|"))
            }
        }

        let digest = SHA256.hash(data: Data(lines.joined(separator: "\n").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Exact Ceil Division & Quantity Metrics

    /// Exact `Decimal` ceiling division (`ceil(numerator / denominator)`).
    /// Returns `0` when `numerator <= 0` or `denominator <= 0`.
    public static func ceilDivision(_ numerator: Decimal, by denominator: Decimal) -> Int {
        guard !numerator.isNaN, !denominator.isNaN,
              numerator > .zero, denominator > .zero else {
            return 0
        }

        var rawQuotient = numerator / denominator
        var candidate = Decimal()
        NSDecimalRound(&candidate, &rawQuotient, 0, .down)

        while candidate > .zero && (candidate - Decimal(1)) * denominator >= numerator {
            candidate -= Decimal(1)
        }
        while candidate * denominator < numerator {
            candidate += Decimal(1)
        }

        if candidate >= Decimal(Int.max) {
            return Int.max
        }
        return NSDecimalNumber(decimal: candidate).intValue
    }

    // swiftlint:disable function_parameter_count
    /// Computes shortage, remaining need, pack-rounded purchase quantity, and review flag.
    public static func computeMetrics(
        requiredBase: Decimal,
        onHandBase: Decimal,
        purchasedBase: Decimal,
        excludedAsStaple: Bool,
        packQuantity: Decimal?,
        packUnit: MeasurementUnit?,
        baseUnit: MeasurementUnit,
        purchaseOverrideBase: Decimal?
    ) -> ShoppingQuantityMetrics {
        // swiftlint:enable function_parameter_count
        let safeRequired = max(Decimal.zero, requiredBase)
        let safeOnHand = max(Decimal.zero, onHandBase)
        let safePurchased = max(Decimal.zero, purchasedBase)
        let shortage = excludedAsStaple ? Decimal.zero : max(Decimal.zero, safeRequired - safeOnHand)
        let remaining = max(Decimal.zero, shortage - safePurchased)

        var packCount: Int?
        var packSizeBase: Decimal?
        var packPlanned: Decimal?

        if let packQuantity, !packQuantity.isNaN, packQuantity > .zero,
           let packUnit,
           let convertedPackSize = packUnit.convert(packQuantity, to: baseUnit),
           convertedPackSize > .zero {
            let count = ceilDivision(remaining, by: convertedPackSize)
            packCount = count
            packSizeBase = convertedPackSize
            packPlanned = Decimal(count) * convertedPackSize
        }

        let plannedPurchase: Decimal
        let needsReview: Bool
        if let override = purchaseOverrideBase, !override.isNaN {
            let safeOverride = max(Decimal.zero, override)
            plannedPurchase = safeOverride
            needsReview = safeOverride < remaining
        } else {
            plannedPurchase = packPlanned ?? remaining
            needsReview = false
        }

        return ShoppingQuantityMetrics(
            requiredBase: safeRequired, onHandBase: safeOnHand, purchasedBase: safePurchased,
            shortageBase: shortage, remainingBase: remaining, packCount: packCount,
            packSizeBase: packSizeBase, packPlannedPurchaseBase: packPlanned,
            plannedPurchaseBase: plannedPurchase, needsReview: needsReview
        )
    }

    // MARK: - Aggregation

    private struct AggregationBucket {
        let aggregationKey: String
        let ingredientID: UUID
        let name: String
        let amountKind: AmountKind
        let unitGroup: UnitGroup?
        let baseUnit: MeasurementUnit
        let qualitative: QualitativeAmount?
        var requiredBaseQuantity: Decimal
        let defaultSupplierID: UUID?
        let packQuantity: Decimal?
        let packUnit: MeasurementUnit?
        let isStaple: Bool
        let defaultExcludedAsStaple: Bool
        var contributions: [ComputedContribution]
    }

    /// Aggregates all menu recipes into grouped shopping items, reporting empty recipes separately.
    public static func aggregate(_ input: AggregationInput) throws -> AggregationResult {
        let sourceFingerprint = fingerprint(for: input)
        var emptyRecipeNames: [String] = []
        var buckets: [String: AggregationBucket] = [:]

        for menuRecipe in input.menuRecipes {
            let multiplier = try menuRecipe.baseUnit.multiplier(
                targetQuantity: menuRecipe.targetQuantity,
                targetUnit: menuRecipe.targetUnit,
                baseQuantity: menuRecipe.baseQuantity
            )

            if menuRecipe.ingredients.isEmpty {
                emptyRecipeNames.append(menuRecipe.recipeName)
                continue
            }

            for ingredient in menuRecipe.ingredients {
                try accumulateIngredient(
                    ingredient,
                    menuRecipe: menuRecipe,
                    multiplier: multiplier,
                    input: input,
                    buckets: &buckets
                )
            }
        }

        let items = buckets.values
            .map { bucket in
                ComputedShoppingItem(
                    aggregationKey: bucket.aggregationKey, ingredientID: bucket.ingredientID,
                    name: bucket.name, amountKind: bucket.amountKind, unitGroup: bucket.unitGroup,
                    baseUnit: bucket.baseUnit, qualitative: bucket.qualitative,
                    requiredBaseQuantity: bucket.requiredBaseQuantity,
                    defaultSupplierID: bucket.defaultSupplierID, packQuantity: bucket.packQuantity,
                    packUnit: bucket.packUnit, isStaple: bucket.isStaple,
                    defaultExcludedAsStaple: bucket.defaultExcludedAsStaple, contributions: bucket.contributions
                )
            }
            .sorted { lhs, rhs in
                if lhs.name != rhs.name {
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                if lhs.amountKind != rhs.amountKind {
                    return lhs.amountKind == .quantified
                }
                return lhs.aggregationKey < rhs.aggregationKey
            }

        return AggregationResult(items: items, emptyRecipeNames: emptyRecipeNames, fingerprint: sourceFingerprint)
    }

    private static func accumulateIngredient(
        _ ingredient: RecipeIngredientInput,
        menuRecipe: MenuRecipeInput,
        multiplier: Decimal,
        input: AggregationInput,
        buckets: inout [String: AggregationBucket]
    ) throws {
        switch ingredient.amountKind {
        case .quantified:
            try accumulateQuantified(ingredient, menuRecipe: menuRecipe, multiplier: multiplier, input: input, buckets: &buckets)
        case .qualitative:
            try accumulateQualitative(ingredient, menuRecipe: menuRecipe, input: input, buckets: &buckets)
        }
    }

    private static func accumulateQuantified(
        _ ingredient: RecipeIngredientInput,
        menuRecipe: MenuRecipeInput,
        multiplier: Decimal,
        input: AggregationInput,
        buckets: inout [String: AggregationBucket]
    ) throws {
        let meta = input.ingredientsByID[ingredient.ingredientID]
        let ingredientName = meta?.name ?? "不明な食材"

        guard let rawQuantity = ingredient.quantity, !rawQuantity.isNaN else {
            throw CalculationError.missingIngredientQuantity(ingredientName: ingredientName)
        }
        guard rawQuantity > .zero else {
            throw CalculationError.nonPositiveIngredientQuantity(ingredientName: ingredientName, quantity: rawQuantity)
        }

        let scaledOriginal = rawQuantity * multiplier
        let baseUnit = ingredient.unit.baseUnit
        let normalizedBase = ingredient.unit.toBase(scaledOriginal)
        let key = aggregationKey(
            ingredientID: ingredient.ingredientID, amountKind: .quantified,
            unitGroup: ingredient.unit.group, qualitative: nil
        )
        let contribution = ComputedContribution(
            menuPlanItemID: menuRecipe.menuPlanItemID, recipeID: menuRecipe.recipeID,
            recipeName: menuRecipe.recipeName, originalQuantity: rawQuantity, originalUnit: ingredient.unit,
            scaledOriginalQuantity: scaledOriginal, normalizedQuantity: normalizedBase,
            normalizedUnit: baseUnit, qualitative: nil, note: ingredient.note, isOptional: ingredient.isOptional
        )

        if var existing = buckets[key] {
            existing.requiredBaseQuantity += normalizedBase
            existing.contributions.append(contribution)
            buckets[key] = existing
            return
        }

        let pack = compatiblePackSetting(meta: meta, baseUnit: baseUnit)
        let isStaple = meta?.isStaple ?? false
        buckets[key] = AggregationBucket(
            aggregationKey: key, ingredientID: ingredient.ingredientID, name: ingredientName,
            amountKind: .quantified, unitGroup: ingredient.unit.group, baseUnit: baseUnit,
            qualitative: nil, requiredBaseQuantity: normalizedBase,
            defaultSupplierID: meta?.defaultSupplierID, packQuantity: pack?.quantity,
            packUnit: pack?.unit, isStaple: isStaple,
            defaultExcludedAsStaple: isStaple && input.defaultExcludeStaples, contributions: [contribution]
        )
    }

    private static func accumulateQualitative(
        _ ingredient: RecipeIngredientInput,
        menuRecipe: MenuRecipeInput,
        input: AggregationInput,
        buckets: inout [String: AggregationBucket]
    ) throws {
        let meta = input.ingredientsByID[ingredient.ingredientID]
        let ingredientName = meta?.name ?? "不明な食材"

        guard let qualitative = ingredient.qualitative else {
            throw CalculationError.missingQualitativeAmount(ingredientName: ingredientName)
        }

        let baseUnit = ingredient.unit.baseUnit
        let key = aggregationKey(
            ingredientID: ingredient.ingredientID, amountKind: .qualitative,
            unitGroup: nil, qualitative: qualitative
        )
        let contribution = ComputedContribution(
            menuPlanItemID: menuRecipe.menuPlanItemID, recipeID: menuRecipe.recipeID,
            recipeName: menuRecipe.recipeName, originalQuantity: nil, originalUnit: ingredient.unit,
            scaledOriginalQuantity: nil, normalizedQuantity: nil, normalizedUnit: baseUnit,
            qualitative: qualitative, note: ingredient.note, isOptional: ingredient.isOptional
        )

        if var existing = buckets[key] {
            existing.contributions.append(contribution)
            buckets[key] = existing
            return
        }

        let isStaple = meta?.isStaple ?? false
        buckets[key] = AggregationBucket(
            aggregationKey: key, ingredientID: ingredient.ingredientID, name: ingredientName,
            amountKind: .qualitative, unitGroup: nil, baseUnit: baseUnit,
            qualitative: qualitative, requiredBaseQuantity: .zero,
            defaultSupplierID: meta?.defaultSupplierID, packQuantity: nil, packUnit: nil,
            isStaple: isStaple, defaultExcludedAsStaple: isStaple && input.defaultExcludeStaples,
            contributions: [contribution]
        )
    }

    // MARK: - Check Toggle

    /// Applies exact check-ON / check-OFF state transitions for purchased quantity accounting.
    public static func toggleCheck(
        currentChecked: Bool,
        purchasedBase: Decimal,
        lastCheckedIncrement: Decimal,
        plannedPurchaseBase: Decimal,
        isQualitative: Bool
    ) -> CheckToggleResult {
        let safePurchased = max(Decimal.zero, purchasedBase)

        if currentChecked {
            let reverted = max(Decimal.zero, safePurchased - max(Decimal.zero, lastCheckedIncrement))
            return CheckToggleResult(checked: false, purchasedBase: reverted, lastCheckedIncrement: .zero)
        }

        let increment = isQualitative ? Decimal.zero : max(Decimal.zero, plannedPurchaseBase)
        return CheckToggleResult(
            checked: true,
            purchasedBase: safePurchased + increment,
            lastCheckedIncrement: increment
        )
    }
}

// MARK: - Recalculation Preview & Reconciliation

public extension ShoppingCalculator {
    /// Computes a non-destructive preview of differences between an existing shopping list
    /// and a freshly aggregated set of requirements.
    static func previewRecalculation(
        existing: [ExistingShoppingItemState],
        incoming: [ComputedShoppingItem]
    ) -> RecalculationDiff {
        let existingByKey = keyedExistingMap(existing)
        let incomingKeys = Set(incoming.map(\.aggregationKey))

        var added: [RecalculationDiffEntry] = []
        var increased: [RecalculationDiffEntry] = []
        var decreased: [RecalculationDiffEntry] = []
        var needsReview: [RecalculationDiffEntry] = []

        for item in incoming {
            if let old = existingByKey[item.aggregationKey] {
                appendMatchedDiff(
                    old: old,
                    incoming: item,
                    added: &added,
                    increased: &increased,
                    decreased: &decreased,
                    needsReview: &needsReview
                )
            } else {
                added.append(makeAddedEntry(for: item))
            }
        }

        let (removed, retainedPurchased) = collectRemovedDiffEntries(
            existing: existing,
            incomingKeys: incomingKeys
        )

        return RecalculationDiff(
            added: added, increased: increased, decreased: decreased,
            removed: removed, retainedPurchased: retainedPurchased, needsReview: needsReview
        )
    }

    /// Reconciles existing shopping list state with newly aggregated items, preserving manual items,
    /// purchased quantities, on-hand inventory, supplier overrides, and retained purchased history.
    static func applyRecalculation(
        existing: [ExistingShoppingItemState],
        incoming: [ComputedShoppingItem]
    ) -> [ReconciledShoppingItem] {
        let existingByKey = keyedExistingMap(existing)
        let incomingKeys = Set(incoming.map(\.aggregationKey))
        var result: [ReconciledShoppingItem] = []

        for item in incoming {
            let reconciled = reconcileIncomingItem(item, existing: existingByKey[item.aggregationKey], sortOrder: result.count)
            result.append(reconciled)
        }

        for old in existing where old.sourceKind != .manual {
            guard let key = old.aggregationKey, !incomingKeys.contains(key), old.purchasedBaseQuantity > .zero else {
                continue
            }
            result.append(makeRetainedPurchasedItem(from: old, sortOrder: result.count))
        }

        for manual in existing where manual.sourceKind == .manual {
            result.append(makePreservedManualItem(from: manual, sortOrder: result.count))
        }

        return result
    }
}

// MARK: - Private Helpers

private extension ShoppingCalculator {
    struct MatchedItemEvaluation {
        let metrics: ShoppingQuantityMetrics
        let newChecked: Bool
        let newLastCheckedIncrement: Decimal
        let willUncheck: Bool
    }

    static func evaluateMatchedItem(
        old: ExistingShoppingItemState,
        incoming: ComputedShoppingItem
    ) -> MatchedItemEvaluation {
        let metrics = computeMetrics(
            requiredBase: incoming.requiredBaseQuantity,
            onHandBase: old.onHandBaseQuantity,
            purchasedBase: old.purchasedBaseQuantity,
            excludedAsStaple: old.excludedAsStaple,
            packQuantity: incoming.packQuantity,
            packUnit: incoming.packUnit,
            baseUnit: incoming.baseUnit,
            purchaseOverrideBase: old.purchaseOverrideBase
        )

        if incoming.amountKind == .quantified, old.checked, metrics.remainingBase > .zero {
            return MatchedItemEvaluation(
                metrics: metrics,
                newChecked: false,
                newLastCheckedIncrement: .zero,
                willUncheck: true
            )
        }

        return MatchedItemEvaluation(
            metrics: metrics,
            newChecked: old.checked,
            newLastCheckedIncrement: incoming.amountKind == .qualitative ? .zero : old.lastCheckedIncrement,
            willUncheck: false
        )
    }

    static func makeAddedEntry(for item: ComputedShoppingItem) -> RecalculationDiffEntry {
        let metrics = computeMetrics(
            requiredBase: item.requiredBaseQuantity, onHandBase: .zero, purchasedBase: .zero,
            excludedAsStaple: item.defaultExcludedAsStaple, packQuantity: item.packQuantity,
            packUnit: item.packUnit, baseUnit: item.baseUnit, purchaseOverrideBase: nil
        )
        return RecalculationDiffEntry(
            aggregationKey: item.aggregationKey, name: item.name, amountKind: item.amountKind,
            baseUnit: item.baseUnit, qualitative: item.qualitative, changeKind: .added,
            previousRequiredBase: nil, newRequiredBase: item.requiredBaseQuantity,
            purchasedBase: .zero, additionalRemainingBase: metrics.remainingBase,
            willUncheck: false, needsReview: false
        )
    }

    // swiftlint:disable:next function_parameter_count
    static func appendMatchedDiff(
        old: ExistingShoppingItemState,
        incoming: ComputedShoppingItem,
        added: inout [RecalculationDiffEntry],
        increased: inout [RecalculationDiffEntry],
        decreased: inout [RecalculationDiffEntry],
        needsReview: inout [RecalculationDiffEntry]
    ) {
        let eval = evaluateMatchedItem(old: old, incoming: incoming)
        if old.sourceKind == .retainedPurchased {
            added.append(makeMatchedEntry(old: old, incoming: incoming, eval: eval, changeKind: .added, previous: .zero))
        } else if incoming.requiredBaseQuantity > old.requiredBaseQuantity {
            increased.append(makeMatchedEntry(old: old, incoming: incoming, eval: eval, changeKind: .increased))
        } else if incoming.requiredBaseQuantity < old.requiredBaseQuantity {
            decreased.append(makeMatchedEntry(old: old, incoming: incoming, eval: eval, changeKind: .decreased))
        }
        if eval.metrics.needsReview {
            needsReview.append(makeMatchedEntry(old: old, incoming: incoming, eval: eval, changeKind: .needsReview))
        }
    }

    static func makeMatchedEntry(
        old: ExistingShoppingItemState,
        incoming: ComputedShoppingItem,
        eval: MatchedItemEvaluation,
        changeKind: RecalculationChangeKind,
        previous: Decimal? = nil
    ) -> RecalculationDiffEntry {
        RecalculationDiffEntry(
            aggregationKey: incoming.aggregationKey, name: incoming.name, amountKind: incoming.amountKind,
            baseUnit: incoming.baseUnit, qualitative: incoming.qualitative, changeKind: changeKind,
            previousRequiredBase: previous ?? old.requiredBaseQuantity, newRequiredBase: incoming.requiredBaseQuantity,
            purchasedBase: old.purchasedBaseQuantity, additionalRemainingBase: eval.metrics.remainingBase,
            willUncheck: eval.willUncheck, needsReview: eval.metrics.needsReview
        )
    }

    static func collectRemovedDiffEntries(
        existing: [ExistingShoppingItemState],
        incomingKeys: Set<String>
    ) -> (removed: [RecalculationDiffEntry], retained: [RecalculationDiffEntry]) {
        var removed: [RecalculationDiffEntry] = []
        var retained: [RecalculationDiffEntry] = []

        for old in existing where old.sourceKind != .manual {
            guard let key = old.aggregationKey, !incomingKeys.contains(key) else { continue }
            if old.purchasedBaseQuantity > .zero {
                if old.sourceKind != .retainedPurchased {
                    retained.append(makeDroppedEntry(old: old, key: key, changeKind: .retainedAsPurchased, newRequired: .zero))
                }
            } else if old.sourceKind == .recipe {
                removed.append(makeDroppedEntry(old: old, key: key, changeKind: .removed, newRequired: nil))
            }
        }
        return (removed, retained)
    }

    static func makeDroppedEntry(
        old: ExistingShoppingItemState,
        key: String,
        changeKind: RecalculationChangeKind,
        newRequired: Decimal?
    ) -> RecalculationDiffEntry {
        RecalculationDiffEntry(
            aggregationKey: key, name: old.name, amountKind: old.amountKind,
            baseUnit: old.baseUnit, qualitative: old.qualitative, changeKind: changeKind,
            previousRequiredBase: old.requiredBaseQuantity, newRequiredBase: newRequired,
            purchasedBase: old.purchasedBaseQuantity, additionalRemainingBase: .zero,
            willUncheck: false, needsReview: false
        )
    }

    static func reconcileIncomingItem(
        _ item: ComputedShoppingItem,
        existing old: ExistingShoppingItemState?,
        sortOrder: Int
    ) -> ReconciledShoppingItem {
        guard let old else {
            return ReconciledShoppingItem(
                existingID: nil, aggregationKey: item.aggregationKey, ingredientID: item.ingredientID,
                name: item.name, amountKind: item.amountKind, baseUnit: item.baseUnit,
                qualitative: item.qualitative, requiredBaseQuantity: item.requiredBaseQuantity,
                onHandBaseQuantity: .zero, purchasedBaseQuantity: .zero, lastCheckedIncrement: .zero,
                purchaseOverrideBase: nil, packQuantitySnapshot: item.packQuantity,
                packUnitSnapshot: item.packUnit, supplierID: item.defaultSupplierID, checked: false,
                excludedAsStaple: item.defaultExcludedAsStaple, needsReview: false,
                sourceKind: .recipe, notes: "", sortOrder: sortOrder, contributions: item.contributions
            )
        }

        let eval = evaluateMatchedItem(old: old, incoming: item)
        return ReconciledShoppingItem(
            existingID: old.id, aggregationKey: item.aggregationKey, ingredientID: item.ingredientID,
            name: item.name, amountKind: item.amountKind, baseUnit: item.baseUnit,
            qualitative: item.qualitative, requiredBaseQuantity: item.requiredBaseQuantity,
            onHandBaseQuantity: old.onHandBaseQuantity, purchasedBaseQuantity: old.purchasedBaseQuantity,
            lastCheckedIncrement: eval.newLastCheckedIncrement, purchaseOverrideBase: old.purchaseOverrideBase,
            packQuantitySnapshot: item.packQuantity, packUnitSnapshot: item.packUnit,
            supplierID: old.supplierID, checked: eval.newChecked, excludedAsStaple: old.excludedAsStaple,
            needsReview: eval.metrics.needsReview, sourceKind: .recipe, notes: old.notes,
            sortOrder: sortOrder, contributions: item.contributions
        )
    }

    static func makeRetainedPurchasedItem(from old: ExistingShoppingItemState, sortOrder: Int) -> ReconciledShoppingItem {
        makePreservedItem(from: old, sourceKind: .retainedPurchased, requiredBase: .zero, needsReview: false, sortOrder: sortOrder)
    }

    static func makePreservedManualItem(from manual: ExistingShoppingItemState, sortOrder: Int) -> ReconciledShoppingItem {
        makePreservedItem(
            from: manual, sourceKind: .manual, requiredBase: manual.requiredBaseQuantity,
            needsReview: manual.needsReview, sortOrder: sortOrder
        )
    }

    static func makePreservedItem(
        from state: ExistingShoppingItemState,
        sourceKind: ShoppingItemSourceKind,
        requiredBase: Decimal,
        needsReview: Bool,
        sortOrder: Int
    ) -> ReconciledShoppingItem {
        ReconciledShoppingItem(
            existingID: state.id, aggregationKey: state.aggregationKey, ingredientID: state.ingredientID,
            name: state.name, amountKind: state.amountKind, baseUnit: state.baseUnit,
            qualitative: state.qualitative, requiredBaseQuantity: requiredBase,
            onHandBaseQuantity: state.onHandBaseQuantity, purchasedBaseQuantity: state.purchasedBaseQuantity,
            lastCheckedIncrement: state.lastCheckedIncrement, purchaseOverrideBase: state.purchaseOverrideBase,
            packQuantitySnapshot: state.packQuantitySnapshot, packUnitSnapshot: state.packUnitSnapshot,
            supplierID: state.supplierID, checked: state.checked, excludedAsStaple: state.excludedAsStaple,
            needsReview: needsReview, sourceKind: sourceKind, notes: state.notes,
            sortOrder: sortOrder, contributions: []
        )
    }

    static func keyedExistingMap(
        _ existing: [ExistingShoppingItemState]
    ) -> [String: ExistingShoppingItemState] {
        var map: [String: ExistingShoppingItemState] = [:]
        for item in existing where item.sourceKind != .manual {
            if let key = item.aggregationKey, map[key] == nil {
                map[key] = item
            }
        }
        return map
    }

    static func compatiblePackSetting(
        meta: IngredientMetadataInput?,
        baseUnit: MeasurementUnit
    ) -> (quantity: Decimal, unit: MeasurementUnit)? {
        guard let meta,
              let packQuantity = meta.purchasePackQuantity,
              !packQuantity.isNaN,
              packQuantity > .zero else {
            return nil
        }
        let packUnit = meta.purchasePackUnit ?? meta.defaultUnit
        guard packUnit.isCompatible(with: baseUnit) else {
            return nil
        }
        return (packQuantity, packUnit)
    }

    static func sortedMenusForFingerprint(_ menus: [MenuRecipeInput]) -> [MenuRecipeInput] {
        menus.sorted { lhs, rhs in
            if lhs.recipeID != rhs.recipeID { return lhs.recipeID.uuidString < rhs.recipeID.uuidString }
            if lhs.menuPlanItemID != rhs.menuPlanItemID { return lhs.menuPlanItemID.uuidString < rhs.menuPlanItemID.uuidString }
            if lhs.targetUnit.rawValue != rhs.targetUnit.rawValue { return lhs.targetUnit.rawValue < rhs.targetUnit.rawValue }
            return canonicalDecimalString(lhs.targetQuantity) < canonicalDecimalString(rhs.targetQuantity)
        }
    }

    static func sortedIngredientsForFingerprint(_ rows: [RecipeIngredientInput]) -> [RecipeIngredientInput] {
        rows.sorted { lhs, rhs in
            if lhs.ingredientID != rhs.ingredientID { return lhs.ingredientID.uuidString < rhs.ingredientID.uuidString }
            if lhs.amountKind.rawValue != rhs.amountKind.rawValue { return lhs.amountKind.rawValue < rhs.amountKind.rawValue }
            if lhs.unit.rawValue != rhs.unit.rawValue { return lhs.unit.rawValue < rhs.unit.rawValue }
            let lhsQual = lhs.qualitative?.rawValue ?? ""
            let rhsQual = rhs.qualitative?.rawValue ?? ""
            if lhsQual != rhsQual { return lhsQual < rhsQual }
            let lhsQty = lhs.quantity.map(canonicalDecimalString) ?? ""
            let rhsQty = rhs.quantity.map(canonicalDecimalString) ?? ""
            if lhsQty != rhsQty { return lhsQty < rhsQty }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    static func canonicalDecimalString(_ value: Decimal) -> String {
        BackupDecimalCodec.encode(value)
    }
}

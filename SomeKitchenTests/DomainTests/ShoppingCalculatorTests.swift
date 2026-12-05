import Foundation
import Testing
@testable import SomeKitchen

@Suite("ShoppingCalculator & Formatting")
struct ShoppingCalculatorTests {
    private static let sampleDate = BusinessDate(year: 2026, month: 12, day: 5)!

    // MARK: - T02 / T05: Base Units & Scaling

    @Test("T02 & T05: RecipeBaseUnit calculates exact Decimal multipliers across base units")
    func recipeBaseMultipliers() throws {
        // 1kg -> 2.5kg = 2.5
        let weightMult = try RecipeBaseUnit.kilogram.multiplier(
            targetQuantity: Decimal(string: "2.5")!,
            targetUnit: .kilogram,
            baseQuantity: Decimal(1)
        )
        #expect(weightMult == Decimal(string: "2.5"))

        // 1kg -> 500g = 0.5
        let crossWeightMult = try RecipeBaseUnit.kilogram.multiplier(
            targetQuantity: Decimal(500),
            targetUnit: .gram,
            baseQuantity: Decimal(1)
        )
        #expect(crossWeightMult == Decimal(string: "0.5"))

        // 10食 -> 25食 = 2.5
        let servingMult = try RecipeBaseUnit.serving.multiplier(
            targetQuantity: Decimal(25),
            targetUnit: .serving,
            baseQuantity: Decimal(10)
        )
        #expect(servingMult == Decimal(string: "2.5"))

        // 5本 -> 12本 = 2.4
        let stickMult = try RecipeBaseUnit.stick.multiplier(
            targetQuantity: Decimal(12),
            targetUnit: .stick,
            baseQuantity: Decimal(5)
        )
        #expect(stickMult == Decimal(string: "2.4"))
    }

    @Test("RecipeBaseUnit rejects non-positive quantities and incompatible target units")
    func recipeBaseMultiplierErrors() {
        #expect(throws: CalculationError.nonPositiveBaseQuantity(0)) {
            _ = try RecipeBaseUnit.kilogram.multiplier(targetQuantity: 1, targetUnit: .kilogram, baseQuantity: 0)
        }
        #expect(throws: CalculationError.nonPositiveTargetQuantity(-2)) {
            _ = try RecipeBaseUnit.serving.multiplier(targetQuantity: -2, targetUnit: .serving, baseQuantity: 10)
        }
        #expect(throws: CalculationError.incompatibleBaseUnit(recipeBaseUnit: .kilogram, targetUnit: .serving)) {
            _ = try RecipeBaseUnit.kilogram.multiplier(targetQuantity: 10, targetUnit: .serving, baseQuantity: 1)
        }
    }

    // MARK: - T03: Unit Conversion & Aggregation

    @Test("T03: Aggregates 400g + 0.6kg = 1kg and tablespoon + teaspoon + L in mL")
    func unitConversionAndAggregation() throws {
        let porkID = UUID()
        let soyID = UUID()
        let ingredientsByID: [UUID: IngredientMetadataInput] = [
            porkID: IngredientMetadataInput(id: porkID, name: "豚こま肉", defaultUnit: .gram),
            soyID: IngredientMetadataInput(id: soyID, name: "醤油", defaultUnit: .milliliter, isStaple: true)
        ]

        let recipeA = MenuRecipeInput(
            recipeID: UUID(),
            recipeName: "豚汁",
            baseQuantity: 1,
            baseUnit: .kilogram,
            targetQuantity: 1,
            targetUnit: .kilogram,
            ingredients: [
                RecipeIngredientInput(ingredientID: porkID, quantity: 400, unit: .gram),
                RecipeIngredientInput(ingredientID: soyID, quantity: 2, unit: .tablespoon)
            ]
        )
        let recipeB = MenuRecipeInput(
            recipeID: UUID(),
            recipeName: "肉じゃが",
            baseQuantity: 10,
            baseUnit: .serving,
            targetQuantity: 10,
            targetUnit: .serving,
            ingredients: [
                RecipeIngredientInput(ingredientID: porkID, quantity: Decimal(string: "0.6")!, unit: .kilogram),
                RecipeIngredientInput(ingredientID: soyID, quantity: 1, unit: .teaspoon)
            ]
        )

        let result = try ShoppingCalculator.aggregate(
            AggregationInput(
                businessDate: Self.sampleDate,
                menuRecipes: [recipeA, recipeB],
                ingredientsByID: ingredientsByID,
                defaultExcludeStaples: true
            )
        )

        #expect(result.emptyRecipeNames.isEmpty)
        #expect(result.items.count == 2)

        let pork = try #require(result.items.first { $0.ingredientID == porkID })
        #expect(pork.baseUnit == .gram)
        #expect(pork.requiredBaseQuantity == Decimal(1000))
        #expect(pork.contributions.count == 2)
        #expect(QuantityFormatter.formatBaseQuantity(pork.requiredBaseQuantity, baseUnit: pork.baseUnit) == "1kg")

        let soy = try #require(result.items.first { $0.ingredientID == soyID })
        #expect(soy.baseUnit == .milliliter)
        // 大さじ2 (30mL) + 小さじ1 (5mL) = 35mL
        #expect(soy.requiredBaseQuantity == Decimal(35))
        #expect(soy.defaultExcludedAsStaple)
        #expect(QuantityFormatter.formatBaseQuantity(soy.requiredBaseQuantity, baseUnit: soy.baseUnit) == "35mL")
    }

    // MARK: - T04: Incompatible Units Kept Separate

    @Test("T04: Same ingredient with incompatible unit groups or qualitative amounts remains separate")
    func incompatibleUnitsRemainSeparate() throws {
        let gingerID = UUID()
        let meta = IngredientMetadataInput(id: gingerID, name: "しょうが", defaultUnit: .gram)
        let menu = MenuRecipeInput(
            recipeID: UUID(),
            recipeName: "生姜焼き",
            baseQuantity: 1,
            baseUnit: .kilogram,
            targetQuantity: 1,
            targetUnit: .kilogram,
            ingredients: [
                RecipeIngredientInput(ingredientID: gingerID, quantity: 50, unit: .gram),
                RecipeIngredientInput(ingredientID: gingerID, quantity: 15, unit: .milliliter),
                RecipeIngredientInput(ingredientID: gingerID, quantity: 2, unit: .piece),
                RecipeIngredientInput(ingredientID: gingerID, amountKind: .qualitative, unit: .gram, qualitative: .toTaste),
                RecipeIngredientInput(ingredientID: gingerID, amountKind: .qualitative, unit: .gram, qualitative: .aLittle)
            ]
        )

        let result = try ShoppingCalculator.aggregate(
            AggregationInput(businessDate: Self.sampleDate, menuRecipes: [menu], ingredientsByID: [gingerID: meta])
        )

        #expect(result.items.count == 5)
        let weightBucket = try #require(result.items.first { $0.unitGroup == .weight })
        let volumeBucket = try #require(result.items.first { $0.unitGroup == .volume })
        let pieceBucket = try #require(result.items.first { $0.unitGroup == .piece })
        let toTasteBucket = try #require(result.items.first { $0.qualitative == .toTaste })
        let aLittleBucket = try #require(result.items.first { $0.qualitative == .aLittle })

        #expect(weightBucket.requiredBaseQuantity == Decimal(50))
        #expect(volumeBucket.requiredBaseQuantity == Decimal(15))
        #expect(pieceBucket.requiredBaseQuantity == Decimal(2))
        #expect(toTasteBucket.amountKind == .qualitative)
        #expect(aLittleBucket.amountKind == .qualitative)
    }

    @Test("Empty-ingredient recipes are skipped and reported in emptyRecipeNames")
    func emptyRecipeWarning() throws {
        let menu = MenuRecipeInput(
            recipeID: UUID(),
            recipeName: "季節の漬物（材料未登録）",
            baseQuantity: 10,
            baseUnit: .serving,
            targetQuantity: 10,
            targetUnit: .serving,
            ingredients: []
        )

        let result = try ShoppingCalculator.aggregate(
            AggregationInput(businessDate: Self.sampleDate, menuRecipes: [menu], ingredientsByID: [:])
        )

        #expect(result.items.isEmpty)
        #expect(result.emptyRecipeNames == ["季節の漬物（材料未登録）"])
    }

    // MARK: - T06: On-Hand Subtraction & Staple Exclusion

    @Test("T06: On-hand inventory and staple exclusion compute exact shortage and remaining")
    func onHandAndStapleExclusion() {
        let partial = ShoppingCalculator.computeMetrics(
            requiredBase: 1000,
            onHandBase: 300,
            purchasedBase: 0,
            excludedAsStaple: false,
            packQuantity: nil,
            packUnit: nil,
            baseUnit: .gram,
            purchaseOverrideBase: nil
        )
        #expect(partial.shortageBase == Decimal(700))
        #expect(partial.remainingBase == Decimal(700))
        #expect(partial.plannedPurchaseBase == Decimal(700))

        let excessOnHand = ShoppingCalculator.computeMetrics(
            requiredBase: 1000,
            onHandBase: 1500,
            purchasedBase: 0,
            excludedAsStaple: false,
            packQuantity: nil,
            packUnit: nil,
            baseUnit: .gram,
            purchaseOverrideBase: nil
        )
        #expect(excessOnHand.shortageBase == .zero)
        #expect(excessOnHand.remainingBase == .zero)

        let stapleExcluded = ShoppingCalculator.computeMetrics(
            requiredBase: 500,
            onHandBase: 0,
            purchasedBase: 0,
            excludedAsStaple: true,
            packQuantity: nil,
            packUnit: nil,
            baseUnit: .gram,
            purchaseOverrideBase: nil
        )
        #expect(stapleExcluded.shortageBase == .zero)
        #expect(stapleExcluded.remainingBase == .zero)
        #expect(stapleExcluded.plannedPurchaseBase == .zero)
    }

    // MARK: - T07: Exact Ceil Division & Pack Rounding

    @Test("T07: Exact Decimal ceilDivision boundary cases", arguments: [
        ("0", "500", 0),
        ("-100", "500", 0),
        ("100", "0", 0),
        ("1", "500", 1),
        ("499.99", "500", 1),
        ("500", "500", 1),
        ("500.01", "500", 2),
        ("700", "500", 2),
        ("1000", "500", 2),
        ("1000.01", "500", 3),
        ("0.9", "0.3", 3),
        ("1", "0.3", 4)
    ])
    func ceilDivisionBoundaries(numeratorText: String, denominatorText: String, expected: Int) throws {
        let num = try #require(Decimal(string: numeratorText))
        let den = try #require(Decimal(string: denominatorText))
        #expect(ShoppingCalculator.ceilDivision(num, by: den) == expected)
    }

    @Test("T07: Pack rounding 700g remaining with 500g pack yields 2袋（1kg）")
    func packRoundingMetricsAndFormatting() {
        let metrics = ShoppingCalculator.computeMetrics(
            requiredBase: 1000,
            onHandBase: 300,
            purchasedBase: 0,
            excludedAsStaple: false,
            packQuantity: 500,
            packUnit: .gram,
            baseUnit: .gram,
            purchaseOverrideBase: nil
        )

        #expect(metrics.remainingBase == Decimal(700))
        #expect(metrics.packCount == 2)
        #expect(metrics.packSizeBase == Decimal(500))
        #expect(metrics.packPlannedPurchaseBase == Decimal(1000))
        #expect(metrics.plannedPurchaseBase == Decimal(1000))
        #expect(!metrics.needsReview)

        let formatted = QuantityFormatter.formatPackPurchase(
            packCount: metrics.packCount ?? 0,
            packQuantity: 500,
            packUnit: .gram,
            totalBaseQuantity: metrics.plannedPurchaseBase,
            baseUnit: .gram
        )
        #expect(formatted == "2袋（1kg）")
    }

    // MARK: - T09: Check Toggle & Recalculation Reconciliation

    @Test("T09: Check ON/OFF toggles purchased quantity cleanly without losing partial history")
    func checkToggleAccounting() {
        // Prior partial purchase 400g + checking OFF->ON for 600g planned
        let checked = ShoppingCalculator.toggleCheck(
            currentChecked: false,
            purchasedBase: 400,
            lastCheckedIncrement: 0,
            plannedPurchaseBase: 600,
            isQualitative: false
        )
        #expect(checked.checked)
        #expect(checked.purchasedBase == Decimal(1000))
        #expect(checked.lastCheckedIncrement == Decimal(600))

        // Unchecking reverts only lastCheckedIncrement (600g), keeping prior 400g
        let unchecked = ShoppingCalculator.toggleCheck(
            currentChecked: true,
            purchasedBase: checked.purchasedBase,
            lastCheckedIncrement: checked.lastCheckedIncrement,
            plannedPurchaseBase: 0,
            isQualitative: false
        )
        #expect(!unchecked.checked)
        #expect(unchecked.purchasedBase == Decimal(400))
        #expect(unchecked.lastCheckedIncrement == .zero)

        // Qualitative items never modify numeric purchased quantity
        let qualChecked = ShoppingCalculator.toggleCheck(
            currentChecked: false,
            purchasedBase: 0,
            lastCheckedIncrement: 0,
            plannedPurchaseBase: 500,
            isQualitative: true
        )
        #expect(qualChecked.checked)
        #expect(qualChecked.purchasedBase == .zero)
        #expect(qualChecked.lastCheckedIncrement == .zero)
    }

    @Test("T09: Recalculation preserves manual/purchased items, unchecks increased need, and flags override review")
    func recalculationPreviewAndApply() throws {
        let porkID = UUID()
        let carrotID = UUID()
        let onionID = UUID()
        let supplierID = UUID()

        let porkKey = ShoppingCalculator.aggregationKey(
            ingredientID: porkID, amountKind: .quantified, unitGroup: .weight, qualitative: nil
        )
        let carrotKey = ShoppingCalculator.aggregationKey(
            ingredientID: carrotID, amountKind: .quantified, unitGroup: .weight, qualitative: nil
        )
        let onionKey = ShoppingCalculator.aggregationKey(
            ingredientID: onionID, amountKind: .quantified, unitGroup: .weight, qualitative: nil
        )

        let existing: [ExistingShoppingItemState] = [
            // Already purchased 1000g & checked; menu will increase to 1500g -> must uncheck!
            ExistingShoppingItemState(
                id: UUID(), aggregationKey: porkKey, ingredientID: porkID, name: "豚こま肉",
                amountKind: .quantified, baseUnit: .gram, requiredBaseQuantity: 1000,
                onHandBaseQuantity: 0, purchasedBaseQuantity: 1000, lastCheckedIncrement: 1000,
                supplierID: supplierID, checked: true, notes: "特売確認"
            ),
            // Has purchaseOverride 200g; incoming remaining will be 500g -> needsReview = true
            ExistingShoppingItemState(
                id: UUID(), aggregationKey: carrotKey, ingredientID: carrotID, name: "にんじん",
                amountKind: .quantified, baseUnit: .gram, requiredBaseQuantity: 200,
                onHandBaseQuantity: 100, purchasedBaseQuantity: 0, purchaseOverrideBase: 200
            ),
            // Removed from menu, but already purchased 300g -> retainedPurchased
            ExistingShoppingItemState(
                id: UUID(), aggregationKey: onionKey, ingredientID: onionID, name: "玉ねぎ",
                amountKind: .quantified, baseUnit: .gram, requiredBaseQuantity: 300,
                purchasedBaseQuantity: 300, checked: true
            ),
            // Manual item must survive untouched
            ExistingShoppingItemState(
                id: UUID(), aggregationKey: nil, ingredientID: nil, name: "キッチンペーパー",
                amountKind: .quantified, baseUnit: .pack, requiredBaseQuantity: 2,
                sourceKind: .manual, notes: "業務スーパー"
            )
        ]

        let incoming: [ComputedShoppingItem] = [
            ComputedShoppingItem(
                aggregationKey: porkKey, ingredientID: porkID, name: "豚こま肉",
                amountKind: .quantified, unitGroup: .weight, baseUnit: .gram, qualitative: nil,
                requiredBaseQuantity: 1500, defaultSupplierID: nil, packQuantity: 500, packUnit: .gram,
                isStaple: false, defaultExcludedAsStaple: false, contributions: []
            ),
            ComputedShoppingItem(
                aggregationKey: carrotKey, ingredientID: carrotID, name: "にんじん",
                amountKind: .quantified, unitGroup: .weight, baseUnit: .gram, qualitative: nil,
                requiredBaseQuantity: 600, defaultSupplierID: nil, packQuantity: nil, packUnit: nil,
                isStaple: false, defaultExcludedAsStaple: false, contributions: []
            )
        ]

        let diff = ShoppingCalculator.previewRecalculation(existing: existing, incoming: incoming)
        #expect(diff.hasChanges)
        #expect(diff.increased.count == 2)
        #expect(diff.increased.first { $0.aggregationKey == porkKey }?.willUncheck == true)
        #expect(diff.increased.first { $0.aggregationKey == porkKey }?.additionalRemainingBase == Decimal(500))
        #expect(diff.needsReview.count == 1)
        #expect(diff.needsReview.first?.aggregationKey == carrotKey)
        #expect(diff.retainedPurchased.count == 1)
        #expect(diff.retainedPurchased.first?.aggregationKey == onionKey)

        let reconciled = ShoppingCalculator.applyRecalculation(existing: existing, incoming: incoming)
        #expect(reconciled.count == 4)

        let recPork = try #require(reconciled.first { $0.aggregationKey == porkKey })
        #expect(!recPork.checked)
        #expect(recPork.purchasedBaseQuantity == Decimal(1000))
        #expect(recPork.lastCheckedIncrement == .zero)
        #expect(recPork.supplierID == supplierID)
        #expect(recPork.notes == "特売確認")

        let recCarrot = try #require(reconciled.first { $0.aggregationKey == carrotKey })
        #expect(recCarrot.needsReview)
        #expect(recCarrot.onHandBaseQuantity == Decimal(100))

        let recOnion = try #require(reconciled.first { $0.aggregationKey == onionKey })
        #expect(recOnion.sourceKind == .retainedPurchased)
        #expect(recOnion.requiredBaseQuantity == .zero)
        #expect(recOnion.purchasedBaseQuantity == Decimal(300))

        let recManual = try #require(reconciled.first { $0.sourceKind == .manual })
        #expect(recManual.name == "キッチンペーパー")
        #expect(recManual.notes == "業務スーパー")
    }

    // MARK: - Fingerprint Determinism

    @Test("Fingerprint is deterministic across input ordering and sensitive to recipe edits")
    func deterministicFingerprint() {
        let ingA = UUID()
        let ingB = UUID()
        let menuA = MenuRecipeInput(
            menuPlanItemID: UUID(), recipeID: UUID(), recipeName: "A",
            baseQuantity: 1, baseUnit: .kilogram, targetQuantity: 1, targetUnit: .kilogram,
            ingredients: [RecipeIngredientInput(ingredientID: ingA, quantity: 100, unit: .gram)]
        )
        let menuB = MenuRecipeInput(
            menuPlanItemID: UUID(), recipeID: UUID(), recipeName: "B",
            baseQuantity: 10, baseUnit: .serving, targetQuantity: 10, targetUnit: .serving,
            ingredients: [RecipeIngredientInput(ingredientID: ingB, quantity: 2, unit: .piece)]
        )
        let meta: [UUID: IngredientMetadataInput] = [
            ingA: IngredientMetadataInput(id: ingA, name: "A", defaultUnit: .gram),
            ingB: IngredientMetadataInput(id: ingB, name: "B", defaultUnit: .piece)
        ]

        let fp1 = ShoppingCalculator.fingerprint(
            for: AggregationInput(businessDate: Self.sampleDate, menuRecipes: [menuA, menuB], ingredientsByID: meta)
        )
        let fp2 = ShoppingCalculator.fingerprint(
            for: AggregationInput(businessDate: Self.sampleDate, menuRecipes: [menuB, menuA], ingredientsByID: meta)
        )
        #expect(fp1 == fp2)
        #expect(fp1.count == 64)

        let menuBEdited = MenuRecipeInput(
            menuPlanItemID: menuB.menuPlanItemID, recipeID: menuB.recipeID, recipeName: "B",
            baseQuantity: 10, baseUnit: .serving, targetQuantity: 15, targetUnit: .serving,
            ingredients: menuB.ingredients
        )
        let fp3 = ShoppingCalculator.fingerprint(
            for: AggregationInput(businessDate: Self.sampleDate, menuRecipes: [menuA, menuBEdited], ingredientsByID: meta)
        )
        #expect(fp1 != fp3)
    }

    // MARK: - T10: Share Text & Formatting & Validation

    @Test("T10: ShoppingShareFormatter groups by supplier with 未分類 last and respects includeChecked")
    func shareFormatterGrouping() {
        let items: [ShareableShoppingItem] = [
            ShareableShoppingItem(name: "塩", supplierName: nil, quantityText: "1袋", checked: false),
            ShareableShoppingItem(name: "豚こま肉", supplierName: "精肉店", supplierSortOrder: 2, quantityText: "2袋（1kg）", checked: false),
            ShareableShoppingItem(
                name: "にんじん", supplierName: "八百屋", supplierSortOrder: 1,
                quantityText: "3本", checked: false, notes: "泥付き可"
            ),
            ShareableShoppingItem(name: "キャベツ", supplierName: "八百屋", supplierSortOrder: 1, quantityText: "1個", checked: true)
        ]

        let uncheckedText = ShoppingShareFormatter.formatText(businessDate: Self.sampleDate, items: items, includeChecked: false)
        #expect(uncheckedText.contains("【買い物リスト】2026年12月5日（土）"))
        #expect(!uncheckedText.contains("キャベツ"))
        #expect(uncheckedText.contains("- ☐ にんじん：3本（泥付き可）"))

        let veggieRange = uncheckedText.range(of: "■ 八百屋")
        let butcherRange = uncheckedText.range(of: "■ 精肉店")
        let otherRange = uncheckedText.range(of: "■ 未分類")
        #expect(veggieRange != nil && butcherRange != nil && otherRange != nil)
        if let v = veggieRange, let b = butcherRange, let o = otherRange {
            #expect(v.lowerBound < b.lowerBound)
            #expect(b.lowerBound < o.lowerBound)
        }

        let allText = ShoppingShareFormatter.formatText(businessDate: Self.sampleDate, items: items, includeChecked: true)
        #expect(allText.contains("- ☑ キャベツ：1個"))
    }

    @Test("QuantityFormatter formats spoons, contributions, and parses Japanese full-width decimals")
    func quantityFormatterDetails() {
        #expect(QuantityFormatter.formatExact(2, unit: .tablespoon) == "大さじ2")
        #expect(QuantityFormatter.formatExact(Decimal(string: "1.5")!, unit: .teaspoon) == "小さじ1.5")
        #expect(QuantityFormatter.formatBaseQuantity(1250, baseUnit: .gram) == "1.25kg")
        #expect(QuantityFormatter.formatBaseQuantity(400, baseUnit: .gram) == "400g")
        #expect(QuantityFormatter.formatContribution(
            originalQuantity: 2, originalUnit: .tablespoon,
            normalizedBaseQuantity: 30, baseUnit: .milliliter
        ) == "大さじ2（30mL）")

        #expect(QuantityFormatter.parseDecimal("１２３．４５") == Decimal(string: "123.45"))
        #expect(QuantityFormatter.parseDecimal("1,250.5") == Decimal(string: "1250.5"))
        #expect(QuantityFormatter.parseDecimal("1,23") == nil)
        #expect(QuantityFormatter.parseDecimal("") == nil)
        #expect(QuantityFormatter.parseDecimal("abc") == nil)
    }

    @Test("RecipeValidator enforces required names, positive quantities, and compatible units")
    func recipeValidatorRules() {
        #expect(throws: ValidationError.emptyRecipeName) {
            try RecipeValidator.validateRecipe(name: "  ", baseQuantity: 1)
        }
        #expect(throws: ValidationError.nonPositiveBaseQuantity) {
            try RecipeValidator.validateRecipe(name: "肉じゃが", baseQuantity: 0)
        }
        #expect(throws: ValidationError.incompatibleMenuUnit(recipeBaseUnit: .kilogram, targetUnit: .serving)) {
            try RecipeValidator.validateMenuTarget(targetQuantity: 5, targetUnit: .serving, recipeBaseUnit: .kilogram)
        }
        #expect(throws: ValidationError.incompatiblePackUnit(defaultUnit: .gram, packUnit: .milliliter)) {
            try RecipeValidator.validatePackSetting(packQuantity: 500, packUnit: .milliliter, defaultUnit: .gram)
        }
    }
}

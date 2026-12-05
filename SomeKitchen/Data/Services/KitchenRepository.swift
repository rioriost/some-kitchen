import Foundation
import SwiftData

@MainActor
public final class KitchenRepository {
    public let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Categories

    public func fetchCategories() throws -> [CategoryEntity] {
        let categories = try context.fetch(FetchDescriptor<CategoryEntity>())
        return categories.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    @discardableResult
    public func createCategory(name: String) throws -> CategoryEntity {
        let trimmed = try validateName(name, field: "カテゴリ名")
        let existing = try fetchCategories()
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        let category = CategoryEntity(name: trimmed, sortOrder: nextOrder)
        context.insert(category)
        try persistChanges()
        return category
    }

    public func renameCategory(_ category: CategoryEntity, name: String) throws {
        category.name = try validateName(name, field: "カテゴリ名")
        try persistChanges()
    }

    public func reorderCategories(_ orderedCategories: [CategoryEntity]) throws {
        for (index, category) in orderedCategories.enumerated() {
            category.sortOrder = index
        }
        try persistChanges()
    }

    public func deleteCategory(_ category: CategoryEntity) throws {
        let targetID = category.id
        let recipes = try context.fetch(FetchDescriptor<RecipeEntity>())
        for recipe in recipes where recipe.category?.id == targetID {
            recipe.category = nil
        }
        context.delete(category)
        try persistChanges()
    }

    // MARK: - Suppliers

    public func fetchSuppliers() throws -> [SupplierEntity] {
        let suppliers = try context.fetch(FetchDescriptor<SupplierEntity>())
        return suppliers.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    @discardableResult
    public func createSupplier(name: String) throws -> SupplierEntity {
        let trimmed = try validateName(name, field: "仕入先名")
        let existing = try fetchSuppliers()
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        let supplier = SupplierEntity(name: trimmed, sortOrder: nextOrder)
        context.insert(supplier)
        try persistChanges()
        return supplier
    }

    public func renameSupplier(_ supplier: SupplierEntity, name: String) throws {
        supplier.name = try validateName(name, field: "仕入先名")
        try persistChanges()
    }

    public func reorderSuppliers(_ orderedSuppliers: [SupplierEntity]) throws {
        for (index, supplier) in orderedSuppliers.enumerated() {
            supplier.sortOrder = index
        }
        try persistChanges()
    }

    public func deleteSupplier(_ supplier: SupplierEntity) throws {
        let targetID = supplier.id
        let ingredients = try context.fetch(FetchDescriptor<IngredientEntity>())
        for ingredient in ingredients where ingredient.defaultSupplier?.id == targetID {
            ingredient.defaultSupplier = nil
        }

        let shoppingItems = try context.fetch(FetchDescriptor<ShoppingItemEntity>())
        for item in shoppingItems where item.supplier?.id == targetID {
            item.supplier = nil
        }

        context.delete(supplier)
        try persistChanges()
    }

    // MARK: - Ingredients

    public func fetchIngredients() throws -> [IngredientEntity] {
        let ingredients = try context.fetch(FetchDescriptor<IngredientEntity>())
        return ingredients.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func fetchIngredient(id: UUID) throws -> IngredientEntity? {
        let targetID = id
        var descriptor = FetchDescriptor<IngredientEntity>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func searchIngredients(query: String) throws -> [IngredientEntity] {
        let all = try fetchIngredients()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return all
        }
        return all.filter { ingredient in
            JapaneseNormalizer.matches(query: query, candidates: ingredient.searchableTexts)
        }
    }

    @discardableResult
    public func createIngredient(
        name: String,
        aliases: [String] = [],
        defaultUnit: MeasurementUnit = .gram,
        defaultSupplier: SupplierEntity? = nil,
        purchasePackQuantity: Decimal? = nil,
        purchasePackUnit: MeasurementUnit? = nil,
        isStaple: Bool = false
    ) throws -> IngredientEntity {
        let trimmedName = try validateName(name, field: "食材名")
        try validatePackSetting(
            packQuantity: purchasePackQuantity,
            packUnit: purchasePackUnit,
            defaultUnit: defaultUnit
        )

        let cleanedAliases = sanitizeAliases(aliases, excludingName: trimmedName)
        let resolvedPackUnitRaw: String? = purchasePackQuantity != nil
            ? (purchasePackUnit ?? defaultUnit).rawValue
            : nil

        let ingredient = IngredientEntity(
            name: trimmedName,
            aliases: cleanedAliases,
            defaultUnitRaw: defaultUnit.rawValue,
            defaultSupplier: defaultSupplier,
            purchasePackQuantity: purchasePackQuantity,
            purchasePackUnitRaw: resolvedPackUnitRaw,
            isStaple: isStaple
        )
        context.insert(ingredient)
        try persistChanges()
        return ingredient
    }

    // swiftlint:disable:next function_parameter_count
    public func updateIngredient(
        _ ingredient: IngredientEntity,
        name: String,
        aliases: [String],
        defaultUnit: MeasurementUnit,
        defaultSupplier: SupplierEntity?,
        purchasePackQuantity: Decimal?,
        purchasePackUnit: MeasurementUnit?,
        isStaple: Bool
    ) throws {
        let trimmedName = try validateName(name, field: "食材名")
        try validatePackSetting(
            packQuantity: purchasePackQuantity,
            packUnit: purchasePackUnit,
            defaultUnit: defaultUnit
        )

        ingredient.name = trimmedName
        ingredient.aliases = sanitizeAliases(aliases, excludingName: trimmedName)
        ingredient.defaultUnit = defaultUnit
        ingredient.defaultSupplier = defaultSupplier
        ingredient.purchasePackQuantity = purchasePackQuantity
        ingredient.purchasePackUnit = purchasePackQuantity != nil
            ? (purchasePackUnit ?? defaultUnit)
            : nil
        ingredient.isStaple = isStaple

        try persistChanges()
    }

    public func deleteIngredient(_ ingredient: IngredientEntity) throws {
        let targetID = ingredient.id
        let allRows = try context.fetch(FetchDescriptor<RecipeIngredientEntity>())
        let referencingRows = allRows.filter { $0.ingredient?.id == targetID }

        if !referencingRows.isEmpty {
            var seenNames = Set<String>()
            var recipeNames: [String] = []
            for row in referencingRows {
                let recipeName = row.recipe?.name ?? "不明なレシピ"
                if seenNames.insert(recipeName).inserted {
                    recipeNames.append(recipeName)
                }
            }
            recipeNames.sort { $0.localizedStandardCompare($1) == .orderedAscending }
            throw RepositoryError.ingredientInUse(recipeNames: recipeNames)
        }

        context.delete(ingredient)
        try persistChanges()
    }

    public func mergeIngredient(_ source: IngredientEntity, into target: IngredientEntity) throws {
        guard source.id != target.id else {
            throw RepositoryError.cannotMergeSameIngredient
        }

        let sourceID = source.id
        let targetID = target.id

        let recipeIngredients = try context.fetch(FetchDescriptor<RecipeIngredientEntity>())
        for row in recipeIngredients where row.ingredient?.id == sourceID {
            row.ingredient = target
        }

        let shoppingItems = try context.fetch(FetchDescriptor<ShoppingItemEntity>())
        for item in shoppingItems where item.ingredientID == sourceID {
            item.ingredientID = targetID
            if item.sourceKind != .manual {
                let candidateKey = ShoppingCalculator.aggregationKey(
                    ingredientID: targetID,
                    amountKind: item.amountKind,
                    unitGroup: item.amountKind == .quantified ? item.baseUnit.group : nil,
                    qualitative: item.qualitative
                )
                let siblings = item.list?.items ?? []
                let hasKeyConflict = siblings.contains { sibling in
                    sibling.id != item.id && sibling.aggregationKey == candidateKey
                }
                if !hasKeyConflict {
                    item.aggregationKey = candidateKey
                }
            }
        }

        let mergedAliases = sanitizeAliases(
            target.aliases + [source.name] + source.aliases,
            excludingName: target.name
        )
        target.aliases = mergedAliases

        context.delete(source)
        try persistChanges()
    }

    // MARK: - Internal Helpers

    func persistChanges() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw RepositoryError.saveFailed(error.localizedDescription)
        }
    }

    func validateName(_ name: String, field: String) throws -> String {
        do {
            return try RecipeValidator.validateNonEmptyName(name, field: field)
        } catch let error as ValidationError {
            throw RepositoryError.validationFailed(error)
        }
    }

    func validatePackSetting(
        packQuantity: Decimal?,
        packUnit: MeasurementUnit?,
        defaultUnit: MeasurementUnit
    ) throws {
        do {
            try RecipeValidator.validatePackSetting(
                packQuantity: packQuantity,
                packUnit: packUnit,
                defaultUnit: defaultUnit
            )
        } catch let error as ValidationError {
            throw RepositoryError.validationFailed(error)
        }
    }

    func sanitizeAliases(_ rawAliases: [String], excludingName: String) -> [String] {
        let excluded = excludingName.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        var result: [String] = []
        for alias in rawAliases {
            let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != excluded else { continue }
            if seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}

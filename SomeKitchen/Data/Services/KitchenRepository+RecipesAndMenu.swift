import Foundation
import SwiftData

// MARK: - Recipes

public extension KitchenRepository {
    func fetchRecipes(
        includeArchived: Bool = false,
        searchQuery: String = "",
        categoryID: UUID? = nil,
        sortOrder: RecipeSortOrder = .updatedAtDescending
    ) throws -> [RecipeEntity] {
        var recipes = try context.fetch(FetchDescriptor<RecipeEntity>())

        if !includeArchived {
            recipes = recipes.filter { !$0.isArchived }
        }
        if let categoryID {
            recipes = recipes.filter { $0.category?.id == categoryID }
        }

        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            recipes = recipes.filter { recipe in
                JapaneseNormalizer.matches(
                    query: trimmedQuery,
                    candidates: searchableCandidates(for: recipe)
                )
            }
        }

        return recipes.sorted { lhs, rhs in
            compareRecipes(lhs, rhs, sortOrder: sortOrder)
        }
    }

    func fetchRecipe(id: UUID) throws -> RecipeEntity? {
        let targetID = id
        var descriptor = FetchDescriptor<RecipeEntity>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func saveRecipe(draft: RecipeDraft) throws -> RecipeEntity {
        let trimmedName: String
        do {
            trimmedName = try RecipeValidator.validateRecipe(
                name: draft.name,
                baseQuantity: draft.baseQuantity
            )
        } catch let error as ValidationError {
            throw RepositoryError.validationFailed(error)
        }

        let category = try resolveCategory(id: draft.categoryID)
        let resolvedIngredients = try resolveAndValidateIngredients(draft.ingredients)
        let cleanedSteps = draft.steps
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let now = Date.now
        let (recipe, replacedPhotoID) = try upsertRecipeCore(
            draft: draft,
            trimmedName: trimmedName,
            category: category,
            now: now
        )
        attachChildren(
            ingredients: resolvedIngredients,
            steps: cleanedSteps,
            to: recipe
        )

        if let replacedPhotoID {
            try removePhotoAssetIfUnreferenced(photoID: replacedPhotoID, excludingRecipeID: recipe.id)
        }

        try persistChanges()
        return recipe
    }

    @discardableResult
    func duplicateRecipe(_ source: RecipeEntity) throws -> RecipeEntity {
        let now = Date.now
        let copy = RecipeEntity(
            name: "\(source.name)（コピー）",
            category: source.category,
            baseQuantity: source.baseQuantity,
            baseUnitRaw: source.baseUnitRaw,
            notes: source.notes,
            photoID: source.photoID,
            createdAt: now,
            updatedAt: now,
            archivedAt: nil
        )
        context.insert(copy)

        for (index, row) in source.sortedIngredients.enumerated() {
            let copiedRow = RecipeIngredientEntity(
                recipe: nil,
                ingredient: row.ingredient,
                amountKindRaw: row.amountKindRaw,
                quantity: row.quantity,
                unitRaw: row.unitRaw,
                qualitativeRaw: row.qualitativeRaw,
                note: row.note,
                sortOrder: index,
                isOptional: row.isOptional
            )
            context.insert(copiedRow)
            copiedRow.recipe = copy
        }

        for (index, step) in source.sortedSteps.enumerated() {
            let copiedStep = RecipeStepEntity(
                recipe: nil,
                text: step.text,
                sortOrder: index
            )
            context.insert(copiedStep)
            copiedStep.recipe = copy
        }

        try persistChanges()
        return copy
    }

    func archiveRecipe(_ recipe: RecipeEntity) throws {
        let now = Date.now
        recipe.archivedAt = now
        recipe.updatedAt = now
        try persistChanges()
    }

    func unarchiveRecipe(_ recipe: RecipeEntity) throws {
        recipe.archivedAt = nil
        recipe.updatedAt = .now
        try persistChanges()
    }

    func deleteRecipePermanently(_ recipe: RecipeEntity) throws {
        let recipeID = recipe.id
        let photoID = recipe.photoID
        context.delete(recipe)
        if let photoID {
            try removePhotoAssetIfUnreferenced(photoID: photoID, excludingRecipeID: recipeID)
        }
        try persistChanges()
    }
}

// MARK: - MenuPlans & MenuTemplates

public extension KitchenRepository {
    func fetchMenuPlan(for date: BusinessDate) -> MenuPlanEntity? {
        let dateKey = date.key
        var descriptor = FetchDescriptor<MenuPlanEntity>(
            predicate: #Predicate { $0.businessDateKey == dateKey }
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func fetchOrCreateMenuPlan(for date: BusinessDate) throws -> MenuPlanEntity {
        if let existing = fetchMenuPlan(for: date) {
            return existing
        }
        let plan = MenuPlanEntity(businessDateKey: date.key)
        context.insert(plan)
        try persistChanges()
        return plan
    }

    func existingMenuItem(recipeID: UUID, in plan: MenuPlanEntity) -> MenuPlanItemEntity? {
        plan.sortedItems.first { $0.recipeID == recipeID }
    }

    @discardableResult
    func addRecipe(
        _ recipe: RecipeEntity,
        to plan: MenuPlanEntity,
        targetQuantity: Decimal? = nil,
        targetUnit: RecipeBaseUnit? = nil,
        duplicateMode: DuplicateRecipeMode = .incrementExisting
    ) throws -> MenuPlanItemEntity {
        let item = try insertOrIncrementRecipe(
            recipe,
            in: plan,
            targetQuantity: targetQuantity,
            targetUnit: targetUnit,
            duplicateMode: duplicateMode
        )
        try persistChanges()
        return item
    }

    func updateMenuItem(
        _ item: MenuPlanItemEntity,
        targetQuantity: Decimal,
        targetUnit: RecipeBaseUnit
    ) throws {
        let referenceBaseUnit: RecipeBaseUnit
        if let recipeID = item.recipeID, let recipe = try fetchRecipe(id: recipeID) {
            referenceBaseUnit = recipe.baseUnit
        } else {
            referenceBaseUnit = item.targetUnit
        }

        do {
            try RecipeValidator.validateMenuTarget(
                targetQuantity: targetQuantity,
                targetUnit: targetUnit,
                recipeBaseUnit: referenceBaseUnit
            )
        } catch let error as ValidationError {
            throw RepositoryError.validationFailed(error)
        }

        item.targetQuantity = targetQuantity
        item.targetUnit = targetUnit
        item.menuPlan?.updatedAt = .now
        try persistChanges()
    }

    func deleteMenuItem(_ item: MenuPlanItemEntity) throws {
        item.menuPlan?.updatedAt = .now
        item.menuPlan = nil
        context.delete(item)
        try persistChanges()
    }

    func fetchMenuTemplates() throws -> [MenuTemplateEntity] {
        let templates = try context.fetch(FetchDescriptor<MenuTemplateEntity>())
        return templates.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    @discardableResult
    func saveMenuTemplate(name: String, from plan: MenuPlanEntity) throws -> MenuTemplateEntity {
        let trimmedName = try validateName(name, field: "テンプレート名")
        let validItems = plan.sortedItems.compactMap { item -> (UUID, MenuPlanItemEntity)? in
            guard let recipeID = item.recipeID else { return nil }
            return (recipeID, item)
        }
        guard !validItems.isEmpty else {
            throw RepositoryError.emptyMenuPlan
        }

        let now = Date.now
        let template = MenuTemplateEntity(name: trimmedName, createdAt: now, updatedAt: now)
        context.insert(template)

        for (index, entry) in validItems.enumerated() {
            let templateItem = MenuTemplateItemEntity(
                template: nil,
                recipeID: entry.0,
                recipeNameSnapshot: entry.1.recipeNameSnapshot,
                targetQuantity: entry.1.targetQuantity,
                targetUnitRaw: entry.1.targetUnitRaw,
                sortOrder: index
            )
            context.insert(templateItem)
            templateItem.template = template
        }

        try persistChanges()
        return template
    }

    @discardableResult
    func applyMenuTemplate(
        _ template: MenuTemplateEntity,
        to plan: MenuPlanEntity
    ) throws -> Int {
        var appliedCount = 0
        for templateItem in template.sortedItems {
            guard let recipe = try fetchRecipe(id: templateItem.recipeID),
                  !recipe.isArchived else {
                continue
            }

            let resolvedQuantity: Decimal
            let resolvedUnit: RecipeBaseUnit
            if recipe.baseUnit.isCompatible(with: templateItem.targetUnit),
               templateItem.targetQuantity > .zero {
                resolvedQuantity = templateItem.targetQuantity
                resolvedUnit = templateItem.targetUnit
            } else {
                resolvedQuantity = recipe.baseQuantity
                resolvedUnit = recipe.baseUnit
            }

            _ = try insertOrIncrementRecipe(
                recipe,
                in: plan,
                targetQuantity: resolvedQuantity,
                targetUnit: resolvedUnit,
                duplicateMode: .incrementExisting
            )
            appliedCount += 1
        }

        if appliedCount > 0 {
            try persistChanges()
        }
        return appliedCount
    }

    func deleteMenuTemplate(_ template: MenuTemplateEntity) throws {
        context.delete(template)
        try persistChanges()
    }
}

// MARK: - PhotoAssets

public extension KitchenRepository {
    @discardableResult
    func savePhotoAsset(_ info: StoredPhotoInfo) throws -> PhotoAssetEntity {
        if let existing = fetchPhotoAsset(id: info.id) {
            existing.relativePath = info.relativePath
            existing.mediaType = info.mediaType
            existing.byteCount = info.byteCount
            existing.checksumSHA256 = info.checksumSHA256
            try persistChanges()
            return existing
        }

        let asset = PhotoAssetEntity(
            id: info.id,
            relativePath: info.relativePath,
            mediaType: info.mediaType,
            byteCount: info.byteCount,
            checksumSHA256: info.checksumSHA256
        )
        context.insert(asset)
        try persistChanges()
        return asset
    }

    func fetchPhotoAsset(id: UUID) -> PhotoAssetEntity? {
        let targetID = id
        var descriptor = FetchDescriptor<PhotoAssetEntity>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func referencedPhotoPaths() throws -> Set<String> {
        let recipes = try context.fetch(FetchDescriptor<RecipeEntity>())
        let referencedIDs = Set(recipes.compactMap(\.photoID))
        guard !referencedIDs.isEmpty else {
            return []
        }
        let assets = try context.fetch(FetchDescriptor<PhotoAssetEntity>())
        return Set(
            assets
                .filter { referencedIDs.contains($0.id) }
                .map(\.relativePath)
        )
    }
}

// MARK: - Private Helpers

private extension KitchenRepository {
    func searchableCandidates(for recipe: RecipeEntity) -> [String] {
        var candidates: [String] = [recipe.name, recipe.notes]
        if let categoryName = recipe.category?.name {
            candidates.append(categoryName)
        }
        for row in recipe.ingredients {
            if let ingredient = row.ingredient {
                candidates.append(contentsOf: ingredient.searchableTexts)
            }
            if !row.note.isEmpty {
                candidates.append(row.note)
            }
        }
        return candidates
    }

    func compareRecipes(
        _ lhs: RecipeEntity,
        _ rhs: RecipeEntity,
        sortOrder: RecipeSortOrder
    ) -> Bool {
        switch sortOrder {
        case .updatedAtDescending:
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString

        case .nameAscending:
            let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    func resolveCategory(id: UUID?) throws -> CategoryEntity? {
        guard let categoryID = id else { return nil }
        var descriptor = FetchDescriptor<CategoryEntity>(
            predicate: #Predicate { $0.id == categoryID }
        )
        descriptor.fetchLimit = 1
        guard let category = try context.fetch(descriptor).first else {
            throw RepositoryError.entityNotFound
        }
        return category
    }

    func resolveAndValidateIngredients(
        _ drafts: [RecipeIngredientDraft]
    ) throws -> [(draft: RecipeIngredientDraft, entity: IngredientEntity)] {
        var resolved: [(draft: RecipeIngredientDraft, entity: IngredientEntity)] = []
        resolved.reserveCapacity(drafts.count)

        for draft in drafts {
            guard let ingredient = try fetchIngredient(id: draft.ingredientID) else {
                throw RepositoryError.entityNotFound
            }
            do {
                try RecipeValidator.validateIngredientAmount(
                    ingredientName: ingredient.name,
                    amountKind: draft.amountKind,
                    quantity: draft.quantity,
                    qualitative: draft.qualitative
                )
            } catch let error as ValidationError {
                throw RepositoryError.validationFailed(error)
            }
            resolved.append((draft: draft, entity: ingredient))
        }
        return resolved
    }

    func upsertRecipeCore(
        draft: RecipeDraft,
        trimmedName: String,
        category: CategoryEntity?,
        now: Date
    ) throws -> (recipe: RecipeEntity, replacedPhotoID: UUID?) {
        if let existingID = draft.id {
            guard let existing = try fetchRecipe(id: existingID) else {
                throw RepositoryError.entityNotFound
            }
            let replacedPhotoID = existing.photoID != draft.photoID ? existing.photoID : nil
            existing.name = trimmedName
            existing.category = category
            existing.baseQuantity = draft.baseQuantity
            existing.baseUnit = draft.baseUnit
            existing.notes = draft.notes
            existing.photoID = draft.photoID
            existing.updatedAt = now

            for oldIngredient in Array(existing.ingredients) {
                oldIngredient.recipe = nil
                oldIngredient.ingredient = nil
                context.delete(oldIngredient)
            }
            existing.ingredients = []

            for oldStep in Array(existing.steps) {
                oldStep.recipe = nil
                context.delete(oldStep)
            }
            existing.steps = []

            return (existing, replacedPhotoID)
        }

        let created = RecipeEntity(
            name: trimmedName,
            category: category,
            baseQuantity: draft.baseQuantity,
            baseUnitRaw: draft.baseUnit.rawValue,
            notes: draft.notes,
            photoID: draft.photoID,
            createdAt: now,
            updatedAt: now,
            archivedAt: nil
        )
        context.insert(created)
        return (created, nil)
    }

    func attachChildren(
        ingredients: [(draft: RecipeIngredientDraft, entity: IngredientEntity)],
        steps: [String],
        to recipe: RecipeEntity
    ) {
        for (index, item) in ingredients.enumerated() {
            let row = RecipeIngredientEntity(
                recipe: nil,
                ingredient: item.entity,
                amountKindRaw: item.draft.amountKind.rawValue,
                quantity: item.draft.amountKind == .quantified ? item.draft.quantity : nil,
                unitRaw: item.draft.unit.rawValue,
                qualitativeRaw: item.draft.amountKind == .qualitative ? item.draft.qualitative?.rawValue : nil,
                note: item.draft.note.trimmingCharacters(in: .whitespacesAndNewlines),
                sortOrder: index,
                isOptional: item.draft.isOptional
            )
            context.insert(row)
            row.recipe = recipe
        }

        for (index, stepText) in steps.enumerated() {
            let step = RecipeStepEntity(recipe: nil, text: stepText, sortOrder: index)
            context.insert(step)
            step.recipe = recipe
        }
    }

    func insertOrIncrementRecipe(
        _ recipe: RecipeEntity,
        in plan: MenuPlanEntity,
        targetQuantity: Decimal?,
        targetUnit: RecipeBaseUnit?,
        duplicateMode: DuplicateRecipeMode
    ) throws -> MenuPlanItemEntity {
        let resolvedQuantity = targetQuantity ?? recipe.baseQuantity
        let resolvedUnit = targetUnit ?? recipe.baseUnit

        do {
            try RecipeValidator.validateMenuTarget(
                targetQuantity: resolvedQuantity,
                targetUnit: resolvedUnit,
                recipeBaseUnit: recipe.baseUnit
            )
        } catch let error as ValidationError {
            throw RepositoryError.validationFailed(error)
        }

        if duplicateMode == .incrementExisting,
           let existing = existingMenuItem(recipeID: recipe.id, in: plan) {
            guard let converted = resolvedUnit.measurementUnit.convert(
                resolvedQuantity,
                to: existing.targetUnit.measurementUnit
            ) else {
                throw RepositoryError.validationFailed(
                    .incompatibleMenuUnit(recipeBaseUnit: existing.targetUnit, targetUnit: resolvedUnit)
                )
            }
            existing.targetQuantity += converted
            existing.recipeNameSnapshot = recipe.name
            plan.updatedAt = .now
            return existing
        }

        let nextOrder = (plan.items.map(\.sortOrder).max() ?? -1) + 1
        let item = MenuPlanItemEntity(
            menuPlan: nil,
            recipeID: recipe.id,
            recipeNameSnapshot: recipe.name,
            targetQuantity: resolvedQuantity,
            targetUnitRaw: resolvedUnit.rawValue,
            sortOrder: nextOrder
        )
        context.insert(item)
        item.menuPlan = plan
        plan.updatedAt = .now
        return item
    }

    func removePhotoAssetIfUnreferenced(photoID: UUID, excludingRecipeID: UUID) throws {
        let recipes = try context.fetch(FetchDescriptor<RecipeEntity>())
        let isStillReferenced = recipes.contains { recipe in
            recipe.id != excludingRecipeID && recipe.photoID == photoID
        }
        guard !isStillReferenced, let asset = fetchPhotoAsset(id: photoID) else {
            return
        }
        context.delete(asset)
    }
}

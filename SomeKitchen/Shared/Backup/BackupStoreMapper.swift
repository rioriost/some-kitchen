import Foundation
import SwiftData

@MainActor
enum BackupStoreMapper {
    struct ExportSnapshot {
        let categories: [CategoryEntity]
        let suppliers: [SupplierEntity]
        let photos: [PhotoAssetEntity]
        let ingredients: [IngredientEntity]
        let recipes: [RecipeEntity]
        let recipeIngredients: [RecipeIngredientEntity]
        let recipeSteps: [RecipeStepEntity]
        let menuPlans: [MenuPlanEntity]
        let menuPlanItems: [MenuPlanItemEntity]
        let menuTemplates: [MenuTemplateEntity]
        let menuTemplateItems: [MenuTemplateItemEntity]
        let shoppingLists: [ShoppingListEntity]
        let shoppingItems: [ShoppingItemEntity]
        let shoppingContributions: [ShoppingContributionEntity]
    }

    struct RestoreLookupTables {
        var categoriesByID: [UUID: CategoryEntity] = [:]
        var suppliersByID: [UUID: SupplierEntity] = [:]
        var ingredientsByID: [UUID: IngredientEntity] = [:]
        var recipesByID: [UUID: RecipeEntity] = [:]
        var menuPlansByID: [UUID: MenuPlanEntity] = [:]
        var menuTemplatesByID: [UUID: MenuTemplateEntity] = [:]
        var shoppingListsByID: [UUID: ShoppingListEntity] = [:]
        var shoppingItemsByID: [UUID: ShoppingItemEntity] = [:]
    }

    static func fetchExportSnapshot(from context: ModelContext) throws -> ExportSnapshot {
        ExportSnapshot(
            categories: try context.fetch(FetchDescriptor<CategoryEntity>()),
            suppliers: try context.fetch(FetchDescriptor<SupplierEntity>()),
            photos: try context.fetch(FetchDescriptor<PhotoAssetEntity>()),
            ingredients: try context.fetch(FetchDescriptor<IngredientEntity>()),
            recipes: try context.fetch(FetchDescriptor<RecipeEntity>()),
            recipeIngredients: try context.fetch(FetchDescriptor<RecipeIngredientEntity>()),
            recipeSteps: try context.fetch(FetchDescriptor<RecipeStepEntity>()),
            menuPlans: try context.fetch(FetchDescriptor<MenuPlanEntity>()),
            menuPlanItems: try context.fetch(FetchDescriptor<MenuPlanItemEntity>()),
            menuTemplates: try context.fetch(FetchDescriptor<MenuTemplateEntity>()),
            menuTemplateItems: try context.fetch(FetchDescriptor<MenuTemplateItemEntity>()),
            shoppingLists: try context.fetch(FetchDescriptor<ShoppingListEntity>()),
            shoppingItems: try context.fetch(FetchDescriptor<ShoppingItemEntity>()),
            shoppingContributions: try context.fetch(FetchDescriptor<ShoppingContributionEntity>())
        )
    }

    static func buildPayload(
        from snapshot: ExportSnapshot,
        photoDTOs: [PhotoAssetDTO]
    ) throws -> BackupPayload {
        let categories = snapshot.categories
            .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
            .map { CategoryDTO(id: $0.id, name: $0.name, sortOrder: $0.sortOrder) }

        let suppliers = snapshot.suppliers
            .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
            .map { SupplierDTO(id: $0.id, name: $0.name, sortOrder: $0.sortOrder) }

        let ingredients = snapshot.ingredients
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
            .map { ingredient in
                IngredientDTO(
                    id: ingredient.id,
                    name: ingredient.name,
                    aliases: ingredient.aliases,
                    defaultUnitRaw: ingredient.defaultUnitRaw,
                    defaultSupplierID: ingredient.defaultSupplier?.id,
                    purchasePackQuantity: ingredient.purchasePackQuantity.map(BackupDecimalCodec.encode),
                    purchasePackUnitRaw: ingredient.purchasePackUnitRaw,
                    isStaple: ingredient.isStaple
                )
            }

        return BackupPayload(
            categories: categories,
            suppliers: suppliers,
            ingredients: ingredients,
            recipes: try buildRecipeDTOs(from: snapshot),
            menuPlans: buildMenuPlanDTOs(from: snapshot),
            menuTemplates: buildMenuTemplateDTOs(from: snapshot),
            shoppingLists: try buildShoppingListDTOs(from: snapshot),
            photos: photoDTOs
        )
    }

    static func replaceStoreContents(with payload: BackupPayload, in container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false

        do {
            try deleteAllEntities(in: context)

            var tables = RestoreLookupTables()
            try insertCatalogEntities(from: payload, in: context, tables: &tables)
            try insertRecipeEntities(from: payload, in: context, tables: &tables)
            try insertMenuEntities(from: payload, in: context, tables: &tables)
            try insertShoppingEntities(from: payload, in: context, tables: &tables)

            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

// MARK: - Export Mapping

private extension BackupStoreMapper {
    static func buildRecipeDTOs(from snapshot: ExportSnapshot) throws -> [RecipeDTO] {
        let rowsByRecipeID = Dictionary(grouping: snapshot.recipeIngredients) { $0.recipe?.id }
        let stepsByRecipeID = Dictionary(grouping: snapshot.recipeSteps) { $0.recipe?.id }

        let sortedRecipes = snapshot.recipes.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        return try sortedRecipes.map { recipe in
            let sortedRows = (rowsByRecipeID[recipe.id] ?? [])
                .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }

            let ingredientDTOs: [RecipeIngredientDTO] = try sortedRows.map { row in
                guard let ingredientID = row.ingredient?.id else {
                    throw BackupServiceError.encodingFailed(
                        underlying: "レシピ材料（\(row.id.uuidString)）の食材参照が欠落しています。"
                    )
                }
                return RecipeIngredientDTO(
                    id: row.id,
                    recipeID: recipe.id,
                    ingredientID: ingredientID,
                    amountKindRaw: row.amountKindRaw,
                    quantity: row.quantity.map(BackupDecimalCodec.encode),
                    unitRaw: row.unitRaw,
                    qualitativeRaw: row.qualitativeRaw,
                    note: row.note,
                    sortOrder: row.sortOrder,
                    isOptional: row.isOptional
                )
            }

            let stepDTOs = (stepsByRecipeID[recipe.id] ?? [])
                .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
                .map { RecipeStepDTO(id: $0.id, recipeID: recipe.id, text: $0.text, sortOrder: $0.sortOrder) }

            return RecipeDTO(
                id: recipe.id,
                name: recipe.name,
                categoryID: recipe.category?.id,
                baseQuantity: BackupDecimalCodec.encode(recipe.baseQuantity),
                baseUnitRaw: recipe.baseUnitRaw,
                notes: recipe.notes,
                photoID: recipe.photoID,
                createdAt: recipe.createdAt,
                updatedAt: recipe.updatedAt,
                archivedAt: recipe.archivedAt,
                ingredients: ingredientDTOs,
                steps: stepDTOs
            )
        }
    }

    static func buildMenuPlanDTOs(from snapshot: ExportSnapshot) -> [MenuPlanDTO] {
        let itemsByPlanID = Dictionary(grouping: snapshot.menuPlanItems) { $0.menuPlan?.id }

        return snapshot.menuPlans
            .sorted { ($0.businessDateKey, $0.id.uuidString) < ($1.businessDateKey, $1.id.uuidString) }
            .map { plan in
                let itemDTOs = (itemsByPlanID[plan.id] ?? [])
                    .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
                    .map { item in
                        MenuPlanItemDTO(
                            id: item.id,
                            menuPlanID: plan.id,
                            recipeID: item.recipeID,
                            recipeNameSnapshot: item.recipeNameSnapshot,
                            targetQuantity: BackupDecimalCodec.encode(item.targetQuantity),
                            targetUnitRaw: item.targetUnitRaw,
                            sortOrder: item.sortOrder
                        )
                    }

                return MenuPlanDTO(
                    id: plan.id,
                    businessDateKey: plan.businessDateKey,
                    createdAt: plan.createdAt,
                    updatedAt: plan.updatedAt,
                    items: itemDTOs
                )
            }
    }

    static func buildMenuTemplateDTOs(from snapshot: ExportSnapshot) -> [MenuTemplateDTO] {
        let itemsByTemplateID = Dictionary(grouping: snapshot.menuTemplateItems) { $0.template?.id }

        let sortedTemplates = snapshot.menuTemplates.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        return sortedTemplates.map { template in
            let itemDTOs = (itemsByTemplateID[template.id] ?? [])
                .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
                .map { item in
                    MenuTemplateItemDTO(
                        id: item.id,
                        templateID: template.id,
                        recipeID: item.recipeID,
                        recipeNameSnapshot: item.recipeNameSnapshot,
                        targetQuantity: BackupDecimalCodec.encode(item.targetQuantity),
                        targetUnitRaw: item.targetUnitRaw,
                        sortOrder: item.sortOrder
                    )
                }

            return MenuTemplateDTO(
                id: template.id,
                name: template.name,
                createdAt: template.createdAt,
                updatedAt: template.updatedAt,
                items: itemDTOs
            )
        }
    }

    static func buildShoppingListDTOs(from snapshot: ExportSnapshot) throws -> [ShoppingListDTO] {
        let itemsByListID = Dictionary(grouping: snapshot.shoppingItems) { $0.list?.id }
        let contributionsByItemID = Dictionary(grouping: snapshot.shoppingContributions) { $0.shoppingItem?.id }

        let sortedLists = snapshot.shoppingLists.sorted { lhs, rhs in
            if lhs.businessDateKey != rhs.businessDateKey { return lhs.businessDateKey < rhs.businessDateKey }
            if lhs.generatedAt != rhs.generatedAt { return lhs.generatedAt < rhs.generatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        return try sortedLists.map { list in
            guard let menuPlanID = list.menuPlan?.id else {
                throw BackupServiceError.encodingFailed(
                    underlying: "買い物リスト（\(list.id.uuidString)）の営業日メニュー参照が欠落しています。"
                )
            }

            let itemDTOs = (itemsByListID[list.id] ?? [])
                .sorted { ($0.sortOrder, $0.id.uuidString) < ($1.sortOrder, $1.id.uuidString) }
                .map { item in
                    buildShoppingItemDTO(
                        item,
                        listID: list.id,
                        contributions: contributionsByItemID[item.id] ?? []
                    )
                }

            return ShoppingListDTO(
                id: list.id,
                menuPlanID: menuPlanID,
                businessDateKey: list.businessDateKey,
                generatedAt: list.generatedAt,
                sourceFingerprint: list.sourceFingerprint,
                defaultExcludeStaples: list.defaultExcludeStaples,
                statusRaw: list.statusRaw,
                items: itemDTOs
            )
        }
    }

    static func buildShoppingItemDTO(
        _ item: ShoppingItemEntity,
        listID: UUID,
        contributions: [ShoppingContributionEntity]
    ) -> ShoppingItemDTO {
        let contributionDTOs = contributions
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { contribution in
                ShoppingContributionDTO(
                    id: contribution.id,
                    shoppingItemID: item.id,
                    menuPlanItemID: contribution.menuPlanItemID,
                    recipeNameSnapshot: contribution.recipeNameSnapshot,
                    originalQuantity: contribution.originalQuantity.map(BackupDecimalCodec.encode),
                    originalUnitRaw: contribution.originalUnitRaw,
                    normalizedQuantity: contribution.normalizedQuantity.map(BackupDecimalCodec.encode),
                    normalizedUnitRaw: contribution.normalizedUnitRaw,
                    qualitativeRaw: contribution.qualitativeRaw
                )
            }

        return ShoppingItemDTO(
            id: item.id,
            listID: listID,
            aggregationKey: item.aggregationKey,
            ingredientID: item.ingredientID,
            nameSnapshot: item.nameSnapshot,
            amountKindRaw: item.amountKindRaw,
            baseUnitRaw: item.baseUnitRaw,
            displayUnitRaw: item.displayUnitRaw,
            qualitativeRaw: item.qualitativeRaw,
            requiredQuantity: BackupDecimalCodec.encode(item.requiredQuantity),
            onHandQuantity: BackupDecimalCodec.encode(item.onHandQuantity),
            purchasedQuantity: BackupDecimalCodec.encode(item.purchasedQuantity),
            lastCheckedIncrement: BackupDecimalCodec.encode(item.lastCheckedIncrement),
            purchaseOverride: item.purchaseOverride.map(BackupDecimalCodec.encode),
            packQuantitySnapshot: item.packQuantitySnapshot.map(BackupDecimalCodec.encode),
            packUnitRawSnapshot: item.packUnitRawSnapshot,
            supplierID: item.supplier?.id,
            checked: item.checked,
            excludedAsStaple: item.excludedAsStaple,
            needsReview: item.needsReview,
            sourceKindRaw: item.sourceKindRaw,
            notes: item.notes,
            sortOrder: item.sortOrder,
            contributions: contributionDTOs
        )
    }
}

// MARK: - Restore Insertion

private extension BackupStoreMapper {
    static func deleteAllEntities(in context: ModelContext) throws {
        try deleteEntities(ShoppingContributionEntity.self, in: context)
        try deleteEntities(ShoppingItemEntity.self, in: context)
        try deleteEntities(ShoppingListEntity.self, in: context)
        try deleteEntities(MenuPlanItemEntity.self, in: context)
        try deleteEntities(MenuPlanEntity.self, in: context)
        try deleteEntities(MenuTemplateItemEntity.self, in: context)
        try deleteEntities(MenuTemplateEntity.self, in: context)
        try deleteEntities(RecipeIngredientEntity.self, in: context)
        try deleteEntities(RecipeStepEntity.self, in: context)
        try deleteEntities(RecipeEntity.self, in: context)
        try deleteEntities(IngredientEntity.self, in: context)
        try deleteEntities(PhotoAssetEntity.self, in: context)
        try deleteEntities(SupplierEntity.self, in: context)
        try deleteEntities(CategoryEntity.self, in: context)
    }

    static func deleteEntities<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<T>())
        for entity in existing {
            context.delete(entity)
        }
    }

    static func insertCatalogEntities(
        from payload: BackupPayload,
        in context: ModelContext,
        tables: inout RestoreLookupTables
    ) throws {
        for dto in payload.categories {
            let category = CategoryEntity(id: dto.id, name: dto.name, sortOrder: dto.sortOrder)
            context.insert(category)
            tables.categoriesByID[dto.id] = category
        }

        for dto in payload.suppliers {
            let supplier = SupplierEntity(id: dto.id, name: dto.name, sortOrder: dto.sortOrder)
            context.insert(supplier)
            tables.suppliersByID[dto.id] = supplier
        }

        for dto in payload.photos {
            let photo = PhotoAssetEntity(
                id: dto.id,
                relativePath: dto.relativePath,
                mediaType: dto.mediaType,
                byteCount: dto.byteCount,
                checksumSHA256: dto.checksumSHA256,
                createdAt: dto.createdAt
            )
            context.insert(photo)
        }

        for dto in payload.ingredients {
            let packQuantity = try decodeOptionalDecimal(dto.purchasePackQuantity, field: "purchasePackQuantity")
            let ingredient = IngredientEntity(
                id: dto.id,
                name: dto.name,
                aliases: dto.aliases,
                defaultUnitRaw: dto.defaultUnitRaw,
                defaultSupplier: nil,
                purchasePackQuantity: packQuantity,
                purchasePackUnitRaw: dto.purchasePackUnitRaw,
                isStaple: dto.isStaple
            )
            context.insert(ingredient)
            if let supplierID = dto.defaultSupplierID {
                guard let supplier = tables.suppliersByID[supplierID] else {
                    throw BackupServiceError.restoreFailedAndRolledBack(
                        underlying: "仕入先（\(supplierID.uuidString)）の復元参照が見つかりません。"
                    )
                }
                ingredient.defaultSupplier = supplier
            }
            tables.ingredientsByID[dto.id] = ingredient
        }
    }

    static func insertRecipeEntities(
        from payload: BackupPayload,
        in context: ModelContext,
        tables: inout RestoreLookupTables
    ) throws {
        for dto in payload.recipes {
            let baseQuantity = try decodeDecimal(dto.baseQuantity, field: "baseQuantity")
            let recipe = RecipeEntity(
                id: dto.id,
                name: dto.name,
                category: nil,
                baseQuantity: baseQuantity,
                baseUnitRaw: dto.baseUnitRaw,
                notes: dto.notes,
                photoID: dto.photoID,
                createdAt: dto.createdAt,
                updatedAt: dto.updatedAt,
                archivedAt: dto.archivedAt
            )
            context.insert(recipe)
            if let categoryID = dto.categoryID {
                guard let category = tables.categoriesByID[categoryID] else {
                    throw BackupServiceError.restoreFailedAndRolledBack(
                        underlying: "カテゴリ（\(categoryID.uuidString)）の復元参照が見つかりません。"
                    )
                }
                recipe.category = category
            }
            tables.recipesByID[dto.id] = recipe

            for rowDTO in dto.ingredients {
                guard let ingredient = tables.ingredientsByID[rowDTO.ingredientID] else {
                    throw BackupServiceError.restoreFailedAndRolledBack(
                        underlying: "食材（\(rowDTO.ingredientID.uuidString)）の復元参照が見つかりません。"
                    )
                }
                let quantity = try decodeOptionalDecimal(rowDTO.quantity, field: "quantity")
                let row = RecipeIngredientEntity(
                    id: rowDTO.id,
                    recipe: nil,
                    ingredient: nil,
                    amountKindRaw: rowDTO.amountKindRaw,
                    quantity: quantity,
                    unitRaw: rowDTO.unitRaw,
                    qualitativeRaw: rowDTO.qualitativeRaw,
                    note: rowDTO.note,
                    sortOrder: rowDTO.sortOrder,
                    isOptional: rowDTO.isOptional
                )
                context.insert(row)
                row.recipe = recipe
                row.ingredient = ingredient
            }

            for stepDTO in dto.steps {
                let step = RecipeStepEntity(
                    id: stepDTO.id,
                    recipe: nil,
                    text: stepDTO.text,
                    sortOrder: stepDTO.sortOrder
                )
                context.insert(step)
                step.recipe = recipe
            }
        }
    }

    static func insertMenuEntities(
        from payload: BackupPayload,
        in context: ModelContext,
        tables: inout RestoreLookupTables
    ) throws {
        for planDTO in payload.menuPlans {
            let plan = MenuPlanEntity(
                id: planDTO.id,
                businessDateKey: planDTO.businessDateKey,
                createdAt: planDTO.createdAt,
                updatedAt: planDTO.updatedAt
            )
            context.insert(plan)
            tables.menuPlansByID[planDTO.id] = plan

            for itemDTO in planDTO.items {
                let targetQuantity = try decodeDecimal(itemDTO.targetQuantity, field: "targetQuantity")
                let item = MenuPlanItemEntity(
                    id: itemDTO.id,
                    menuPlan: nil,
                    recipeID: itemDTO.recipeID,
                    recipeNameSnapshot: itemDTO.recipeNameSnapshot,
                    targetQuantity: targetQuantity,
                    targetUnitRaw: itemDTO.targetUnitRaw,
                    sortOrder: itemDTO.sortOrder
                )
                context.insert(item)
                item.menuPlan = plan
            }
        }

        for templateDTO in payload.menuTemplates {
            let template = MenuTemplateEntity(
                id: templateDTO.id,
                name: templateDTO.name,
                createdAt: templateDTO.createdAt,
                updatedAt: templateDTO.updatedAt
            )
            context.insert(template)
            tables.menuTemplatesByID[templateDTO.id] = template

            for itemDTO in templateDTO.items {
                let targetQuantity = try decodeDecimal(itemDTO.targetQuantity, field: "targetQuantity")
                let item = MenuTemplateItemEntity(
                    id: itemDTO.id,
                    template: nil,
                    recipeID: itemDTO.recipeID,
                    recipeNameSnapshot: itemDTO.recipeNameSnapshot,
                    targetQuantity: targetQuantity,
                    targetUnitRaw: itemDTO.targetUnitRaw,
                    sortOrder: itemDTO.sortOrder
                )
                context.insert(item)
                item.template = template
            }
        }
    }

    static func insertShoppingEntities(
        from payload: BackupPayload,
        in context: ModelContext,
        tables: inout RestoreLookupTables
    ) throws {
        for listDTO in payload.shoppingLists {
            guard let menuPlan = tables.menuPlansByID[listDTO.menuPlanID] else {
                throw BackupServiceError.restoreFailedAndRolledBack(
                    underlying: "営業日メニュー（\(listDTO.menuPlanID.uuidString)）の復元参照が見つかりません。"
                )
            }

            let list = ShoppingListEntity(
                id: listDTO.id,
                menuPlan: nil,
                businessDateKey: listDTO.businessDateKey,
                generatedAt: listDTO.generatedAt,
                sourceFingerprint: listDTO.sourceFingerprint,
                defaultExcludeStaples: listDTO.defaultExcludeStaples,
                statusRaw: listDTO.statusRaw
            )
            context.insert(list)
            list.menuPlan = menuPlan
            tables.shoppingListsByID[listDTO.id] = list

            for itemDTO in listDTO.items {
                let item = try makeShoppingItem(from: itemDTO)
                context.insert(item)
                item.list = list
                if let supplierID = itemDTO.supplierID {
                    guard let supplier = tables.suppliersByID[supplierID] else {
                        throw BackupServiceError.restoreFailedAndRolledBack(
                            underlying: "仕入先（\(supplierID.uuidString)）の復元参照が見つかりません。"
                        )
                    }
                    item.supplier = supplier
                }
                tables.shoppingItemsByID[itemDTO.id] = item

                for contribDTO in itemDTO.contributions {
                    let contribution = try makeShoppingContribution(from: contribDTO)
                    context.insert(contribution)
                    contribution.shoppingItem = item
                }
            }
        }
    }

    static func makeShoppingItem(from dto: ShoppingItemDTO) throws -> ShoppingItemEntity {
        ShoppingItemEntity(
            id: dto.id,
            list: nil,
            aggregationKey: dto.aggregationKey,
            ingredientID: dto.ingredientID,
            nameSnapshot: dto.nameSnapshot,
            amountKindRaw: dto.amountKindRaw,
            baseUnitRaw: dto.baseUnitRaw,
            displayUnitRaw: dto.displayUnitRaw,
            qualitativeRaw: dto.qualitativeRaw,
            requiredQuantity: try decodeDecimal(dto.requiredQuantity, field: "requiredQuantity"),
            onHandQuantity: try decodeDecimal(dto.onHandQuantity, field: "onHandQuantity"),
            purchasedQuantity: try decodeDecimal(dto.purchasedQuantity, field: "purchasedQuantity"),
            lastCheckedIncrement: try decodeDecimal(dto.lastCheckedIncrement, field: "lastCheckedIncrement"),
            purchaseOverride: try decodeOptionalDecimal(dto.purchaseOverride, field: "purchaseOverride"),
            packQuantitySnapshot: try decodeOptionalDecimal(dto.packQuantitySnapshot, field: "packQuantitySnapshot"),
            packUnitRawSnapshot: dto.packUnitRawSnapshot,
            supplier: nil,
            checked: dto.checked,
            excludedAsStaple: dto.excludedAsStaple,
            needsReview: dto.needsReview,
            sourceKindRaw: dto.sourceKindRaw,
            notes: dto.notes,
            sortOrder: dto.sortOrder
        )
    }

    static func makeShoppingContribution(from dto: ShoppingContributionDTO) throws -> ShoppingContributionEntity {
        ShoppingContributionEntity(
            id: dto.id,
            shoppingItem: nil,
            menuPlanItemID: dto.menuPlanItemID,
            recipeNameSnapshot: dto.recipeNameSnapshot,
            originalQuantity: try decodeOptionalDecimal(dto.originalQuantity, field: "originalQuantity"),
            originalUnitRaw: dto.originalUnitRaw,
            normalizedQuantity: try decodeOptionalDecimal(dto.normalizedQuantity, field: "normalizedQuantity"),
            normalizedUnitRaw: dto.normalizedUnitRaw,
            qualitativeRaw: dto.qualitativeRaw
        )
    }

    static func decodeDecimal(_ raw: String, field: String) throws -> Decimal {
        guard let value = BackupDecimalCodec.decode(raw) else {
            throw BackupServiceError.restoreFailedAndRolledBack(
                underlying: "数値フィールド（\(field): \(raw)）を解釈できません。"
            )
        }
        return value
    }

    static func decodeOptionalDecimal(_ raw: String?, field: String) throws -> Decimal? {
        guard let raw else { return nil }
        return try decodeDecimal(raw, field: field)
    }
}

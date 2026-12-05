import Foundation
import SwiftData

public enum SomeKitchenSchemaV1: VersionedSchema {
    public static let versionIdentifier = Schema.Version(1, 0, 0)

    public static var models: [any PersistentModel.Type] {
        [
            CategoryModel.self,
            SupplierModel.self,
            PhotoAssetModel.self,
            IngredientModel.self,
            RecipeModel.self,
            RecipeIngredientModel.self,
            RecipeStepModel.self,
            MenuPlanModel.self,
            MenuPlanItemModel.self,
            MenuTemplateModel.self,
            MenuTemplateItemModel.self,
            ShoppingListModel.self,
            ShoppingItemModel.self,
            ShoppingContributionModel.self
        ]
    }

    @Model
    public final class CategoryModel {
        public var id: UUID
        public var name: String
        public var sortOrder: Int

        @Relationship(deleteRule: .nullify, inverse: \RecipeModel.category)
        public var recipes: [RecipeModel] = []

        public init(id: UUID = UUID(), name: String, sortOrder: Int = 0) {
            self.id = id
            self.name = name
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class SupplierModel {
        public var id: UUID
        public var name: String
        public var sortOrder: Int

        @Relationship(deleteRule: .nullify, inverse: \IngredientModel.defaultSupplier)
        public var defaultIngredients: [IngredientModel] = []

        @Relationship(deleteRule: .nullify, inverse: \ShoppingItemModel.supplier)
        public var shoppingItems: [ShoppingItemModel] = []

        public init(id: UUID = UUID(), name: String, sortOrder: Int = 0) {
            self.id = id
            self.name = name
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class PhotoAssetModel {
        public var id: UUID
        public var relativePath: String
        public var mediaType: String
        public var byteCount: Int
        public var checksumSHA256: String
        public var createdAt: Date

        public init(
            id: UUID = UUID(),
            relativePath: String,
            mediaType: String = "image/jpeg",
            byteCount: Int,
            checksumSHA256: String,
            createdAt: Date = .now
        ) {
            self.id = id
            self.relativePath = relativePath
            self.mediaType = mediaType
            self.byteCount = byteCount
            self.checksumSHA256 = checksumSHA256
            self.createdAt = createdAt
        }
    }

    @Model
    public final class IngredientModel {
        public var id: UUID
        public var name: String
        public var aliases: [String]
        public var defaultUnitRaw: String
        public var purchasePackQuantity: Decimal?
        public var purchasePackUnitRaw: String?
        public var isStaple: Bool
        public var defaultSupplier: SupplierModel?

        @Relationship(deleteRule: .nullify, inverse: \RecipeIngredientModel.ingredient)
        public var recipeIngredients: [RecipeIngredientModel] = []

        public init(
            id: UUID = UUID(),
            name: String,
            aliases: [String] = [],
            defaultUnitRaw: String = "g",
            defaultSupplier: SupplierModel? = nil,
            purchasePackQuantity: Decimal? = nil,
            purchasePackUnitRaw: String? = nil,
            isStaple: Bool = false
        ) {
            self.id = id
            self.name = name
            self.aliases = aliases
            self.defaultUnitRaw = defaultUnitRaw
            self.defaultSupplier = defaultSupplier
            self.purchasePackQuantity = purchasePackQuantity
            self.purchasePackUnitRaw = purchasePackUnitRaw
            self.isStaple = isStaple
        }
    }

    @Model
    public final class RecipeModel {
        public var id: UUID
        public var name: String
        public var category: CategoryModel?
        public var baseQuantity: Decimal
        public var baseUnitRaw: String
        public var notes: String
        public var photoID: UUID?
        public var createdAt: Date
        public var updatedAt: Date
        public var archivedAt: Date?

        @Relationship(deleteRule: .cascade, inverse: \RecipeIngredientModel.recipe)
        public var ingredients: [RecipeIngredientModel] = []

        @Relationship(deleteRule: .cascade, inverse: \RecipeStepModel.recipe)
        public var steps: [RecipeStepModel] = []

        public init(
            id: UUID = UUID(),
            name: String,
            category: CategoryModel? = nil,
            baseQuantity: Decimal = 1,
            baseUnitRaw: String = "serving",
            notes: String = "",
            photoID: UUID? = nil,
            createdAt: Date = .now,
            updatedAt: Date = .now,
            archivedAt: Date? = nil
        ) {
            self.id = id
            self.name = name
            self.category = category
            self.baseQuantity = baseQuantity
            self.baseUnitRaw = baseUnitRaw
            self.notes = notes
            self.photoID = photoID
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.archivedAt = archivedAt
        }
    }

    @Model
    public final class RecipeIngredientModel {
        public var id: UUID
        public var recipe: RecipeModel?
        public var ingredient: IngredientModel?
        public var amountKindRaw: String
        public var quantity: Decimal?
        public var unitRaw: String
        public var qualitativeRaw: String?
        public var note: String
        public var sortOrder: Int
        public var isOptional: Bool

        public init(
            id: UUID = UUID(),
            recipe: RecipeModel? = nil,
            ingredient: IngredientModel? = nil,
            amountKindRaw: String = "quantified",
            quantity: Decimal? = nil,
            unitRaw: String = "g",
            qualitativeRaw: String? = nil,
            note: String = "",
            sortOrder: Int = 0,
            isOptional: Bool = false
        ) {
            self.id = id
            self.recipe = recipe
            self.ingredient = ingredient
            self.amountKindRaw = amountKindRaw
            self.quantity = quantity
            self.unitRaw = unitRaw
            self.qualitativeRaw = qualitativeRaw
            self.note = note
            self.sortOrder = sortOrder
            self.isOptional = isOptional
        }
    }

    @Model
    public final class RecipeStepModel {
        public var id: UUID
        public var recipe: RecipeModel?
        public var text: String
        public var sortOrder: Int

        public init(
            id: UUID = UUID(),
            recipe: RecipeModel? = nil,
            text: String,
            sortOrder: Int = 0
        ) {
            self.id = id
            self.recipe = recipe
            self.text = text
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class MenuPlanModel {
        public var id: UUID
        public var businessDateKey: String
        public var createdAt: Date
        public var updatedAt: Date

        @Relationship(deleteRule: .cascade, inverse: \MenuPlanItemModel.menuPlan)
        public var items: [MenuPlanItemModel] = []

        @Relationship(deleteRule: .cascade, inverse: \ShoppingListModel.menuPlan)
        public var shoppingLists: [ShoppingListModel] = []

        public init(
            id: UUID = UUID(),
            businessDateKey: String,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.businessDateKey = businessDateKey
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    public final class MenuPlanItemModel {
        public var id: UUID
        public var menuPlan: MenuPlanModel?
        public var recipeID: UUID?
        public var recipeNameSnapshot: String
        public var targetQuantity: Decimal
        public var targetUnitRaw: String
        public var sortOrder: Int

        public init(
            id: UUID = UUID(),
            menuPlan: MenuPlanModel? = nil,
            recipeID: UUID? = nil,
            recipeNameSnapshot: String,
            targetQuantity: Decimal,
            targetUnitRaw: String,
            sortOrder: Int = 0
        ) {
            self.id = id
            self.menuPlan = menuPlan
            self.recipeID = recipeID
            self.recipeNameSnapshot = recipeNameSnapshot
            self.targetQuantity = targetQuantity
            self.targetUnitRaw = targetUnitRaw
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class MenuTemplateModel {
        public var id: UUID
        public var name: String
        public var createdAt: Date
        public var updatedAt: Date

        @Relationship(deleteRule: .cascade, inverse: \MenuTemplateItemModel.template)
        public var items: [MenuTemplateItemModel] = []

        public init(
            id: UUID = UUID(),
            name: String,
            createdAt: Date = .now,
            updatedAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.createdAt = createdAt
            self.updatedAt = updatedAt
        }
    }

    @Model
    public final class MenuTemplateItemModel {
        public var id: UUID
        public var template: MenuTemplateModel?
        public var recipeID: UUID
        public var recipeNameSnapshot: String
        public var targetQuantity: Decimal
        public var targetUnitRaw: String
        public var sortOrder: Int

        public init(
            id: UUID = UUID(),
            template: MenuTemplateModel? = nil,
            recipeID: UUID,
            recipeNameSnapshot: String,
            targetQuantity: Decimal,
            targetUnitRaw: String,
            sortOrder: Int = 0
        ) {
            self.id = id
            self.template = template
            self.recipeID = recipeID
            self.recipeNameSnapshot = recipeNameSnapshot
            self.targetQuantity = targetQuantity
            self.targetUnitRaw = targetUnitRaw
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class ShoppingListModel {
        public var id: UUID
        public var menuPlan: MenuPlanModel?
        public var businessDateKey: String
        public var generatedAt: Date
        public var sourceFingerprint: String
        public var defaultExcludeStaples: Bool
        public var statusRaw: String

        @Relationship(deleteRule: .cascade, inverse: \ShoppingItemModel.list)
        public var items: [ShoppingItemModel] = []

        public init(
            id: UUID = UUID(),
            menuPlan: MenuPlanModel? = nil,
            businessDateKey: String,
            generatedAt: Date = .now,
            sourceFingerprint: String = "",
            defaultExcludeStaples: Bool = false,
            statusRaw: String = "active"
        ) {
            self.id = id
            self.menuPlan = menuPlan
            self.businessDateKey = businessDateKey
            self.generatedAt = generatedAt
            self.sourceFingerprint = sourceFingerprint
            self.defaultExcludeStaples = defaultExcludeStaples
            self.statusRaw = statusRaw
        }
    }

    @Model
    public final class ShoppingItemModel {
        public var id: UUID
        public var list: ShoppingListModel?
        public var aggregationKey: String?
        public var ingredientID: UUID?
        public var nameSnapshot: String
        public var amountKindRaw: String
        public var baseUnitRaw: String
        public var displayUnitRaw: String
        public var qualitativeRaw: String?
        public var requiredQuantity: Decimal
        public var onHandQuantity: Decimal
        public var purchasedQuantity: Decimal
        public var lastCheckedIncrement: Decimal
        public var purchaseOverride: Decimal?
        public var packQuantitySnapshot: Decimal?
        public var packUnitRawSnapshot: String?
        public var supplier: SupplierModel?
        public var checked: Bool
        public var excludedAsStaple: Bool
        public var needsReview: Bool
        public var sourceKindRaw: String
        public var notes: String
        public var sortOrder: Int

        @Relationship(deleteRule: .cascade, inverse: \ShoppingContributionModel.shoppingItem)
        public var contributions: [ShoppingContributionModel] = []

        public init(
            id: UUID = UUID(),
            list: ShoppingListModel? = nil,
            aggregationKey: String? = nil,
            ingredientID: UUID? = nil,
            nameSnapshot: String,
            amountKindRaw: String = "quantified",
            baseUnitRaw: String = "g",
            displayUnitRaw: String = "g",
            qualitativeRaw: String? = nil,
            requiredQuantity: Decimal = 0,
            onHandQuantity: Decimal = 0,
            purchasedQuantity: Decimal = 0,
            lastCheckedIncrement: Decimal = 0,
            purchaseOverride: Decimal? = nil,
            packQuantitySnapshot: Decimal? = nil,
            packUnitRawSnapshot: String? = nil,
            supplier: SupplierModel? = nil,
            checked: Bool = false,
            excludedAsStaple: Bool = false,
            needsReview: Bool = false,
            sourceKindRaw: String = "recipe",
            notes: String = "",
            sortOrder: Int = 0
        ) {
            self.id = id
            self.list = list
            self.aggregationKey = aggregationKey
            self.ingredientID = ingredientID
            self.nameSnapshot = nameSnapshot
            self.amountKindRaw = amountKindRaw
            self.baseUnitRaw = baseUnitRaw
            self.displayUnitRaw = displayUnitRaw
            self.qualitativeRaw = qualitativeRaw
            self.requiredQuantity = requiredQuantity
            self.onHandQuantity = onHandQuantity
            self.purchasedQuantity = purchasedQuantity
            self.lastCheckedIncrement = lastCheckedIncrement
            self.purchaseOverride = purchaseOverride
            self.packQuantitySnapshot = packQuantitySnapshot
            self.packUnitRawSnapshot = packUnitRawSnapshot
            self.supplier = supplier
            self.checked = checked
            self.excludedAsStaple = excludedAsStaple
            self.needsReview = needsReview
            self.sourceKindRaw = sourceKindRaw
            self.notes = notes
            self.sortOrder = sortOrder
        }
    }

    @Model
    public final class ShoppingContributionModel {
        public var id: UUID
        public var shoppingItem: ShoppingItemModel?
        public var menuPlanItemID: UUID
        public var recipeNameSnapshot: String
        public var originalQuantity: Decimal?
        public var originalUnitRaw: String
        public var normalizedQuantity: Decimal?
        public var normalizedUnitRaw: String
        public var qualitativeRaw: String?

        public init(
            id: UUID = UUID(),
            shoppingItem: ShoppingItemModel? = nil,
            menuPlanItemID: UUID,
            recipeNameSnapshot: String,
            originalQuantity: Decimal? = nil,
            originalUnitRaw: String = "g",
            normalizedQuantity: Decimal? = nil,
            normalizedUnitRaw: String = "g",
            qualitativeRaw: String? = nil
        ) {
            self.id = id
            self.shoppingItem = shoppingItem
            self.menuPlanItemID = menuPlanItemID
            self.recipeNameSnapshot = recipeNameSnapshot
            self.originalQuantity = originalQuantity
            self.originalUnitRaw = originalUnitRaw
            self.normalizedQuantity = normalizedQuantity
            self.normalizedUnitRaw = normalizedUnitRaw
            self.qualitativeRaw = qualitativeRaw
        }
    }
}

public typealias CategoryEntity = SomeKitchenSchemaV1.CategoryModel
public typealias SupplierEntity = SomeKitchenSchemaV1.SupplierModel
public typealias PhotoAssetEntity = SomeKitchenSchemaV1.PhotoAssetModel
public typealias IngredientEntity = SomeKitchenSchemaV1.IngredientModel
public typealias RecipeEntity = SomeKitchenSchemaV1.RecipeModel
public typealias RecipeIngredientEntity = SomeKitchenSchemaV1.RecipeIngredientModel
public typealias RecipeStepEntity = SomeKitchenSchemaV1.RecipeStepModel
public typealias MenuPlanEntity = SomeKitchenSchemaV1.MenuPlanModel
public typealias MenuPlanItemEntity = SomeKitchenSchemaV1.MenuPlanItemModel
public typealias MenuTemplateEntity = SomeKitchenSchemaV1.MenuTemplateModel
public typealias MenuTemplateItemEntity = SomeKitchenSchemaV1.MenuTemplateItemModel
public typealias ShoppingListEntity = SomeKitchenSchemaV1.ShoppingListModel
public typealias ShoppingItemEntity = SomeKitchenSchemaV1.ShoppingItemModel
public typealias ShoppingContributionEntity = SomeKitchenSchemaV1.ShoppingContributionModel

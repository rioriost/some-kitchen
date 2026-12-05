import Foundation
import UniformTypeIdentifiers

/// Backup format constants and UTType definitions.
public enum BackupConstants: Sendable {
    public static let currentFormatVersion = 1
    public static let maxPayloadBytes = 100 * 1024 * 1024
    public static let maxPhotoBytes = 15 * 1024 * 1024
    public static let utTypeIdentifier = "jp.nishigata.somekitchen.backup"
    public static let fileExtension = "somekitchenbackup"

    public static var contentType: UTType {
        UTType(utTypeIdentifier)
            ?? UTType(filenameExtension: fileExtension, conformingTo: .json)
            ?? .json
    }
}

/// Lossless `Decimal` <-> `String` serialization helper for backup JSON payloads.
public enum BackupDecimalCodec: Sendable {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func encode(_ value: Decimal) -> String {
        guard !value.isNaN else {
            return "0"
        }
        if value == .zero {
            return "0"
        }
        var copy = value
        var text = NSDecimalString(&copy, posixLocale)
        if text.contains(".") {
            while text.last == "0" {
                text.removeLast()
            }
            if text.last == "." {
                text.removeLast()
            }
        }
        return text == "-0" ? "0" : text
    }

    public static func decode(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^[+-]?(\d+(\.\d+)?|\.\d+)$"#
        guard trimmed.range(of: pattern, options: .regularExpression) != nil,
              let value = Decimal(string: trimmed, locale: posixLocale),
              !value.isNaN else {
            return nil
        }
        return value
    }
}

/// Top-level versioned backup JSON envelope.
public struct BackupEnvelope: Codable, Equatable, Sendable {
    public let formatVersion: Int
    public let exportedAt: Date
    public let appVersion: String
    public let data: BackupPayload

    public init(
        formatVersion: Int = BackupConstants.currentFormatVersion,
        exportedAt: Date,
        appVersion: String,
        data: BackupPayload
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.data = data
    }

    public static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)

            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: dateString) {
                return date
            }

            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: dateString) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "ISO-8601形式の日時として解釈できません: \(dateString)"
            )
        }
        return decoder
    }
}

/// Full logical data graph exported in a version 1 backup file.
public struct BackupPayload: Codable, Equatable, Sendable {
    public let categories: [CategoryDTO]
    public let suppliers: [SupplierDTO]
    public let ingredients: [IngredientDTO]
    public let recipes: [RecipeDTO]
    public let menuPlans: [MenuPlanDTO]
    public let menuTemplates: [MenuTemplateDTO]
    public let shoppingLists: [ShoppingListDTO]
    public let photos: [PhotoAssetDTO]

    public init(
        categories: [CategoryDTO] = [],
        suppliers: [SupplierDTO] = [],
        ingredients: [IngredientDTO] = [],
        recipes: [RecipeDTO] = [],
        menuPlans: [MenuPlanDTO] = [],
        menuTemplates: [MenuTemplateDTO] = [],
        shoppingLists: [ShoppingListDTO] = [],
        photos: [PhotoAssetDTO] = []
    ) {
        self.categories = categories
        self.suppliers = suppliers
        self.ingredients = ingredients
        self.recipes = recipes
        self.menuPlans = menuPlans
        self.menuTemplates = menuTemplates
        self.shoppingLists = shoppingLists
        self.photos = photos
    }
}

public struct CategoryDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let sortOrder: Int

    public init(id: UUID, name: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }
}

public struct SupplierDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let sortOrder: Int

    public init(id: UUID, name: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }
}

public struct IngredientDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let aliases: [String]
    public let defaultUnitRaw: String
    public let defaultSupplierID: UUID?
    public let purchasePackQuantity: String?
    public let purchasePackUnitRaw: String?
    public let isStaple: Bool

    public init(
        id: UUID,
        name: String,
        aliases: [String] = [],
        defaultUnitRaw: String,
        defaultSupplierID: UUID? = nil,
        purchasePackQuantity: String? = nil,
        purchasePackUnitRaw: String? = nil,
        isStaple: Bool = false
    ) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.defaultUnitRaw = defaultUnitRaw
        self.defaultSupplierID = defaultSupplierID
        self.purchasePackQuantity = purchasePackQuantity
        self.purchasePackUnitRaw = purchasePackUnitRaw
        self.isStaple = isStaple
    }
}

public struct RecipeIngredientDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let recipeID: UUID
    public let ingredientID: UUID
    public let amountKindRaw: String
    public let quantity: String?
    public let unitRaw: String
    public let qualitativeRaw: String?
    public let note: String
    public let sortOrder: Int
    public let isOptional: Bool

    public init(
        id: UUID,
        recipeID: UUID,
        ingredientID: UUID,
        amountKindRaw: String,
        quantity: String? = nil,
        unitRaw: String,
        qualitativeRaw: String? = nil,
        note: String = "",
        sortOrder: Int = 0,
        isOptional: Bool = false
    ) {
        self.id = id
        self.recipeID = recipeID
        self.ingredientID = ingredientID
        self.amountKindRaw = amountKindRaw
        self.quantity = quantity
        self.unitRaw = unitRaw
        self.qualitativeRaw = qualitativeRaw
        self.note = note
        self.sortOrder = sortOrder
        self.isOptional = isOptional
    }
}

public struct RecipeStepDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let recipeID: UUID
    public let text: String
    public let sortOrder: Int

    public init(id: UUID, recipeID: UUID, text: String, sortOrder: Int) {
        self.id = id
        self.recipeID = recipeID
        self.text = text
        self.sortOrder = sortOrder
    }
}

public struct RecipeDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let categoryID: UUID?
    public let baseQuantity: String
    public let baseUnitRaw: String
    public let notes: String
    public let photoID: UUID?
    public let createdAt: Date
    public let updatedAt: Date
    public let archivedAt: Date?
    public let ingredients: [RecipeIngredientDTO]
    public let steps: [RecipeStepDTO]

    public init(
        id: UUID,
        name: String,
        categoryID: UUID? = nil,
        baseQuantity: String,
        baseUnitRaw: String,
        notes: String = "",
        photoID: UUID? = nil,
        createdAt: Date,
        updatedAt: Date,
        archivedAt: Date? = nil,
        ingredients: [RecipeIngredientDTO] = [],
        steps: [RecipeStepDTO] = []
    ) {
        self.id = id
        self.name = name
        self.categoryID = categoryID
        self.baseQuantity = baseQuantity
        self.baseUnitRaw = baseUnitRaw
        self.notes = notes
        self.photoID = photoID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
        self.ingredients = ingredients
        self.steps = steps
    }
}

public struct MenuPlanItemDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let menuPlanID: UUID
    public let recipeID: UUID?
    public let recipeNameSnapshot: String
    public let targetQuantity: String
    public let targetUnitRaw: String
    public let sortOrder: Int

    public init(
        id: UUID,
        menuPlanID: UUID,
        recipeID: UUID? = nil,
        recipeNameSnapshot: String,
        targetQuantity: String,
        targetUnitRaw: String,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.menuPlanID = menuPlanID
        self.recipeID = recipeID
        self.recipeNameSnapshot = recipeNameSnapshot
        self.targetQuantity = targetQuantity
        self.targetUnitRaw = targetUnitRaw
        self.sortOrder = sortOrder
    }
}

public struct MenuPlanDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let businessDateKey: String
    public let createdAt: Date
    public let updatedAt: Date
    public let items: [MenuPlanItemDTO]

    public init(
        id: UUID,
        businessDateKey: String,
        createdAt: Date,
        updatedAt: Date,
        items: [MenuPlanItemDTO] = []
    ) {
        self.id = id
        self.businessDateKey = businessDateKey
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.items = items
    }
}

public struct MenuTemplateItemDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let templateID: UUID
    public let recipeID: UUID
    public let recipeNameSnapshot: String
    public let targetQuantity: String
    public let targetUnitRaw: String
    public let sortOrder: Int

    public init(
        id: UUID,
        templateID: UUID,
        recipeID: UUID,
        recipeNameSnapshot: String = "",
        targetQuantity: String,
        targetUnitRaw: String,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.templateID = templateID
        self.recipeID = recipeID
        self.recipeNameSnapshot = recipeNameSnapshot
        self.targetQuantity = targetQuantity
        self.targetUnitRaw = targetUnitRaw
        self.sortOrder = sortOrder
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        templateID = try container.decode(UUID.self, forKey: .templateID)
        recipeID = try container.decode(UUID.self, forKey: .recipeID)
        recipeNameSnapshot = try container.decodeIfPresent(String.self, forKey: .recipeNameSnapshot) ?? ""
        targetQuantity = try container.decode(String.self, forKey: .targetQuantity)
        targetUnitRaw = try container.decode(String.self, forKey: .targetUnitRaw)
        sortOrder = try container.decode(Int.self, forKey: .sortOrder)
    }
}

public struct MenuTemplateDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let createdAt: Date
    public let updatedAt: Date
    public let items: [MenuTemplateItemDTO]

    public init(
        id: UUID,
        name: String,
        createdAt: Date,
        updatedAt: Date,
        items: [MenuTemplateItemDTO] = []
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.items = items
    }
}

public struct ShoppingContributionDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let shoppingItemID: UUID
    public let menuPlanItemID: UUID
    public let recipeNameSnapshot: String
    public let originalQuantity: String?
    public let originalUnitRaw: String
    public let normalizedQuantity: String?
    public let normalizedUnitRaw: String
    public let qualitativeRaw: String?

    public init(
        id: UUID,
        shoppingItemID: UUID,
        menuPlanItemID: UUID,
        recipeNameSnapshot: String,
        originalQuantity: String? = nil,
        originalUnitRaw: String,
        normalizedQuantity: String? = nil,
        normalizedUnitRaw: String,
        qualitativeRaw: String? = nil
    ) {
        self.id = id
        self.shoppingItemID = shoppingItemID
        self.menuPlanItemID = menuPlanItemID
        self.recipeNameSnapshot = recipeNameSnapshot
        self.originalQuantity = originalQuantity
        self.originalUnitRaw = originalUnitRaw
        self.normalizedQuantity = normalizedQuantity
        self.normalizedUnitRaw = normalizedUnitRaw
        self.qualitativeRaw = qualitativeRaw
    }
}

public struct ShoppingItemDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let listID: UUID
    public let aggregationKey: String?
    public let ingredientID: UUID?
    public let nameSnapshot: String
    public let amountKindRaw: String
    public let baseUnitRaw: String
    public let displayUnitRaw: String
    public let qualitativeRaw: String?
    public let requiredQuantity: String
    public let onHandQuantity: String
    public let purchasedQuantity: String
    public let lastCheckedIncrement: String
    public let purchaseOverride: String?
    public let packQuantitySnapshot: String?
    public let packUnitRawSnapshot: String?
    public let supplierID: UUID?
    public let checked: Bool
    public let excludedAsStaple: Bool
    public let needsReview: Bool
    public let sourceKindRaw: String
    public let notes: String
    public let sortOrder: Int
    public let contributions: [ShoppingContributionDTO]

    public init(
        id: UUID,
        listID: UUID,
        aggregationKey: String? = nil,
        ingredientID: UUID? = nil,
        nameSnapshot: String,
        amountKindRaw: String,
        baseUnitRaw: String,
        displayUnitRaw: String,
        qualitativeRaw: String? = nil,
        requiredQuantity: String,
        onHandQuantity: String = "0",
        purchasedQuantity: String = "0",
        lastCheckedIncrement: String = "0",
        purchaseOverride: String? = nil,
        packQuantitySnapshot: String? = nil,
        packUnitRawSnapshot: String? = nil,
        supplierID: UUID? = nil,
        checked: Bool = false,
        excludedAsStaple: Bool = false,
        needsReview: Bool = false,
        sourceKindRaw: String = ShoppingItemSourceKind.recipe.rawValue,
        notes: String = "",
        sortOrder: Int = 0,
        contributions: [ShoppingContributionDTO] = []
    ) {
        self.id = id
        self.listID = listID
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
        self.supplierID = supplierID
        self.checked = checked
        self.excludedAsStaple = excludedAsStaple
        self.needsReview = needsReview
        self.sourceKindRaw = sourceKindRaw
        self.notes = notes
        self.sortOrder = sortOrder
        self.contributions = contributions
    }
}

public struct ShoppingListDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let menuPlanID: UUID
    public let businessDateKey: String
    public let generatedAt: Date
    public let sourceFingerprint: String
    public let defaultExcludeStaples: Bool
    public let statusRaw: String
    public let items: [ShoppingItemDTO]

    public init(
        id: UUID,
        menuPlanID: UUID,
        businessDateKey: String,
        generatedAt: Date,
        sourceFingerprint: String,
        defaultExcludeStaples: Bool = false,
        statusRaw: String = "active",
        items: [ShoppingItemDTO] = []
    ) {
        self.id = id
        self.menuPlanID = menuPlanID
        self.businessDateKey = businessDateKey
        self.generatedAt = generatedAt
        self.sourceFingerprint = sourceFingerprint
        self.defaultExcludeStaples = defaultExcludeStaples
        self.statusRaw = statusRaw
        self.items = items
    }
}

public struct PhotoAssetDTO: Codable, Equatable, Sendable {
    public let id: UUID
    public let relativePath: String
    public let mediaType: String
    public let byteCount: Int
    public let checksumSHA256: String
    public let createdAt: Date
    public let base64Data: String

    public init(
        id: UUID,
        relativePath: String,
        mediaType: String,
        byteCount: Int,
        checksumSHA256: String,
        createdAt: Date,
        base64Data: String
    ) {
        self.id = id
        self.relativePath = relativePath
        self.mediaType = mediaType
        self.byteCount = byteCount
        self.checksumSHA256 = checksumSHA256
        self.createdAt = createdAt
        self.base64Data = base64Data
    }
}

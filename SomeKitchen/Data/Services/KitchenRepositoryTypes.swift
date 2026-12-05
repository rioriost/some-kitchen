import Foundation

public enum RepositoryError: LocalizedError, Sendable, Equatable {
    case ingredientInUse(recipeNames: [String])
    case cannotMergeSameIngredient
    case entityNotFound
    case validationFailed(ValidationError)
    case emptyMenuPlan
    case cannotDeleteNonManualShoppingItem
    case saveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .ingredientInUse(let recipeNames):
            if recipeNames.isEmpty {
                return "この食材はレシピで使用されているため削除できません。"
            }
            let preview = recipeNames.prefix(5).map { "「\($0)」" }.joined(separator: "・")
            if recipeNames.count > 5 {
                let extra = recipeNames.count - 5
                return "この食材は\(preview)ほか\(extra)件のレシピで使用されているため削除できません。"
            }
            return "この食材は\(preview)で使用されているため削除できません。"
        case .cannotMergeSameIngredient:
            return "同じ食材同士は統合できません。"
        case .entityNotFound:
            return "対象のデータが見つかりませんでした。"
        case .validationFailed(let validationError):
            return validationError.errorDescription
        case .emptyMenuPlan:
            return "メニューに料理が登録されていないためテンプレートを保存できません。"
        case .cannotDeleteNonManualShoppingItem:
            return "レシピから集計された品目は直接削除できません。"
        case .saveFailed(let detail):
            if detail.isEmpty {
                return "データの保存に失敗しました。"
            }
            return "データの保存に失敗しました（\(detail)）。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .ingredientInUse:
            return "レシピから食材を外すか、別の食材へ「統合」してから削除してください。"
        case .cannotMergeSameIngredient:
            return "統合先として別の食材を選択してください。"
        case .entityNotFound:
            return "画面を更新して最新の状態を確認してください。"
        case .validationFailed(let validationError):
            return validationError.recoverySuggestion
        case .emptyMenuPlan:
            return "営業日メニューに1品以上追加してからテンプレートとして保存してください。"
        case .cannotDeleteNonManualShoppingItem:
            return "不要な場合は営業日メニューを変更して再集計するか、手持ち数量や常備品スキップを調整してください。"
        case .saveFailed:
            return "端末の空き容量を確認し、もう一度お試しください。"
        }
    }
}

public enum RecipeSortOrder: String, CaseIterable, Sendable, Identifiable {
    case updatedAtDescending
    case nameAscending

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .updatedAtDescending: return "更新順"
        case .nameAscending: return "名前順"
        }
    }
}

public enum DuplicateRecipeMode: Sendable, Equatable {
    case incrementExisting
    case separateRow
}

public struct RecipeIngredientDraft: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var ingredientID: UUID
    public var amountKind: AmountKind
    public var quantity: Decimal?
    public var unit: MeasurementUnit
    public var qualitative: QualitativeAmount?
    public var note: String
    public var isOptional: Bool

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

public struct RecipeStepDraft: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var text: String

    public init(id: UUID = UUID(), text: String = "") {
        self.id = id
        self.text = text
    }
}

public struct RecipeDraft: Equatable, Sendable {
    public var id: UUID?
    public var name: String
    public var categoryID: UUID?
    public var baseQuantity: Decimal
    public var baseUnit: RecipeBaseUnit
    public var notes: String
    public var photoID: UUID?
    public var ingredients: [RecipeIngredientDraft]
    public var steps: [RecipeStepDraft]

    public init(
        id: UUID? = nil,
        name: String = "",
        categoryID: UUID? = nil,
        baseQuantity: Decimal = 1,
        baseUnit: RecipeBaseUnit = .serving,
        notes: String = "",
        photoID: UUID? = nil,
        ingredients: [RecipeIngredientDraft] = [],
        steps: [RecipeStepDraft] = []
    ) {
        self.id = id
        self.name = name
        self.categoryID = categoryID
        self.baseQuantity = baseQuantity
        self.baseUnit = baseUnit
        self.notes = notes
        self.photoID = photoID
        self.ingredients = ingredients
        self.steps = steps
    }

    public static func from(_ recipe: RecipeEntity) -> RecipeDraft {
        let ingredientDrafts: [RecipeIngredientDraft] = recipe.sortedIngredients.compactMap { row in
            guard let ingredient = row.ingredient else { return nil }
            return RecipeIngredientDraft(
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
        let stepDrafts = recipe.sortedSteps.map { step in
            RecipeStepDraft(id: step.id, text: step.text)
        }
        return RecipeDraft(
            id: recipe.id,
            name: recipe.name,
            categoryID: recipe.category?.id,
            baseQuantity: recipe.baseQuantity,
            baseUnit: recipe.baseUnit,
            notes: recipe.notes,
            photoID: recipe.photoID,
            ingredients: ingredientDrafts,
            steps: stepDrafts
        )
    }
}

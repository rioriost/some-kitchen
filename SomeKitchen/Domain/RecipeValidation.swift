import Foundation

/// Validation errors for recipes, ingredients, menu plan items, and master records.
public enum ValidationError: LocalizedError, Equatable, Sendable {
    case emptyRecipeName
    case nonPositiveBaseQuantity
    case emptyIngredientName
    case missingIngredientQuantity(ingredientName: String)
    case nonPositiveIngredientQuantity(ingredientName: String)
    case missingQualitativeAmount(ingredientName: String)
    case nonPositiveTargetQuantity
    case incompatibleMenuUnit(recipeBaseUnit: RecipeBaseUnit, targetUnit: RecipeBaseUnit)
    case nonPositivePackQuantity
    case incompatiblePackUnit(defaultUnit: MeasurementUnit, packUnit: MeasurementUnit)
    case emptyName(field: String)

    public var errorDescription: String? {
        switch self {
        case .emptyRecipeName:
            return "料理名が入力されていません。"
        case .nonPositiveBaseQuantity:
            return "基本量は0より大きい数値で入力してください。"
        case .emptyIngredientName:
            return "食材名が入力されていません。"
        case .missingIngredientQuantity(let name):
            return "「\(name)」の分量が入力されていません。"
        case .nonPositiveIngredientQuantity(let name):
            return "「\(name)」の分量は0より大きい数値で入力してください。"
        case .missingQualitativeAmount(let name):
            return "「\(name)」の分量表記（適量・少々など）が選択されていません。"
        case .nonPositiveTargetQuantity:
            return "仕込み量は0より大きい数値で入力してください。"
        case .incompatibleMenuUnit(let recipeBaseUnit, let targetUnit):
            return "基本単位（\(recipeBaseUnit.displayName)）と仕込み単位（\(targetUnit.displayName)）は換算できません。"
        case .nonPositivePackQuantity:
            return "購入パックの容量は0より大きい数値で入力してください。"
        case .incompatiblePackUnit(let defaultUnit, let packUnit):
            return "既定単位（\(defaultUnit.displayName)）と購入パック単位（\(packUnit.displayName)）に互換性がありません。"
        case .emptyName(let field):
            return "\(field)が入力されていません。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .emptyRecipeName:
            return "料理名を入力してから保存してください。"
        case .nonPositiveBaseQuantity:
            return "1kgや10食など、正の数を入力してください。"
        case .emptyIngredientName:
            return "食材名を入力するか、既存の食材から選択してください。"
        case .missingIngredientQuantity, .nonPositiveIngredientQuantity:
            return "正の数値を入力するか、分量種別を「適量・少々」に切り替えてください。"
        case .missingQualitativeAmount:
            return "「適量」「少々」「お好みで」のいずれかを選択してください。"
        case .nonPositiveTargetQuantity:
            return "作る量を0より大きい数値で入力してください。"
        case .incompatibleMenuUnit(let recipeBaseUnit, _):
            return "単位を「\(recipeBaseUnit.displayName)」と同じグループに変更してください。"
        case .nonPositivePackQuantity:
            return "パック1つあたりの内容量（例：500g）を正の数値で入力してください。"
        case .incompatiblePackUnit(let defaultUnit, _):
            return "購入パックの単位を「\(defaultUnit.displayName)」と換算できる単位に変更してください。"
        case .emptyName(let field):
            return "\(field)を入力してください。"
        }
    }
}

/// Pure Swift validators for recipe and menu inputs.
public enum RecipeValidator: Sendable {
    @discardableResult
    public static func validateRecipeName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ValidationError.emptyRecipeName
        }
        return trimmed
    }

    public static func validateBaseQuantity(_ quantity: Decimal) throws {
        guard !quantity.isNaN, quantity > .zero else {
            throw ValidationError.nonPositiveBaseQuantity
        }
    }

    @discardableResult
    public static func validateRecipe(name: String, baseQuantity: Decimal) throws -> String {
        let trimmedName = try validateRecipeName(name)
        try validateBaseQuantity(baseQuantity)
        return trimmedName
    }

    public static func validateIngredientAmount(
        ingredientName: String,
        amountKind: AmountKind,
        quantity: Decimal?,
        qualitative: QualitativeAmount?
    ) throws {
        let trimmedName = ingredientName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw ValidationError.emptyIngredientName
        }

        switch amountKind {
        case .quantified:
            guard let quantity, !quantity.isNaN else {
                throw ValidationError.missingIngredientQuantity(ingredientName: trimmedName)
            }
            guard quantity > .zero else {
                throw ValidationError.nonPositiveIngredientQuantity(ingredientName: trimmedName)
            }
        case .qualitative:
            guard qualitative != nil else {
                throw ValidationError.missingQualitativeAmount(ingredientName: trimmedName)
            }
        }
    }

    public static func validateMenuTarget(
        targetQuantity: Decimal,
        targetUnit: RecipeBaseUnit,
        recipeBaseUnit: RecipeBaseUnit
    ) throws {
        guard !targetQuantity.isNaN, targetQuantity > .zero else {
            throw ValidationError.nonPositiveTargetQuantity
        }
        guard recipeBaseUnit.isCompatible(with: targetUnit) else {
            throw ValidationError.incompatibleMenuUnit(
                recipeBaseUnit: recipeBaseUnit,
                targetUnit: targetUnit
            )
        }
    }

    public static func validatePackSetting(
        packQuantity: Decimal?,
        packUnit: MeasurementUnit?,
        defaultUnit: MeasurementUnit
    ) throws {
        if packQuantity == nil && packUnit == nil {
            return
        }
        guard let packQuantity, !packQuantity.isNaN, packQuantity > .zero else {
            throw ValidationError.nonPositivePackQuantity
        }
        let resolvedPackUnit = packUnit ?? defaultUnit
        guard defaultUnit.isCompatible(with: resolvedPackUnit) else {
            throw ValidationError.incompatiblePackUnit(
                defaultUnit: defaultUnit,
                packUnit: resolvedPackUnit
            )
        }
    }

    @discardableResult
    public static func validateNonEmptyName(_ name: String, field: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ValidationError.emptyName(field: field)
        }
        return trimmed
    }
}

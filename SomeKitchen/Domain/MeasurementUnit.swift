import Foundation

/// Compatibility bucket for ingredient measurement units.
/// Units in different groups are never combined automatically (T04).
public enum UnitGroup: String, Codable, Hashable, Sendable, CaseIterable {
    case weight
    case volume
    case piece
    case stick
    case sheet
    case bag
    case bunch
    case pack
    case can
    case block
    case slice
    case cupGo
    case serving

    public var baseUnit: MeasurementUnit {
        switch self {
        case .weight: return .gram
        case .volume: return .milliliter
        case .piece: return .piece
        case .stick: return .stick
        case .sheet: return .sheet
        case .bag: return .bag
        case .bunch: return .bunch
        case .pack: return .pack
        case .can: return .can
        case .block: return .block
        case .slice: return .slice
        case .cupGo: return .cupGo
        case .serving: return .serving
        }
    }
}

/// Ingredient measurement units supporting exact `Decimal` conversions within compatible groups.
/// Uses Japanese culinary spoon standards: 1 tablespoon = 15 mL, 1 teaspoon = 5 mL.
public enum MeasurementUnit: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case gram = "g"
    case kilogram = "kg"
    case milliliter = "mL"
    case liter = "L"
    case tablespoon = "tbsp"
    case teaspoon = "tsp"
    case piece
    case stick
    case sheet
    case bag
    case bunch
    case pack
    case can
    case block
    case slice
    case cupGo
    case serving

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gram: return "g"
        case .kilogram: return "kg"
        case .milliliter: return "mL"
        case .liter: return "L"
        case .tablespoon: return "大さじ"
        case .teaspoon: return "小さじ"
        case .piece: return "個"
        case .stick: return "本"
        case .sheet: return "枚"
        case .bag: return "袋"
        case .bunch: return "束"
        case .pack: return "パック"
        case .can: return "缶"
        case .block: return "丁"
        case .slice: return "切れ"
        case .cupGo: return "合"
        case .serving: return "食"
        }
    }

    public var group: UnitGroup {
        switch self {
        case .gram, .kilogram: return .weight
        case .milliliter, .liter, .tablespoon, .teaspoon: return .volume
        case .piece: return .piece
        case .stick: return .stick
        case .sheet: return .sheet
        case .bag: return .bag
        case .bunch: return .bunch
        case .pack: return .pack
        case .can: return .can
        case .block: return .block
        case .slice: return .slice
        case .cupGo: return .cupGo
        case .serving: return .serving
        }
    }

    public var baseUnit: MeasurementUnit {
        group.baseUnit
    }

    public var factorToBase: Decimal {
        switch self {
        case .gram: return Decimal(1)
        case .kilogram: return Decimal(1000)
        case .milliliter: return Decimal(1)
        case .liter: return Decimal(1000)
        case .tablespoon: return Decimal(15)
        case .teaspoon: return Decimal(5)
        case .piece, .stick, .sheet, .bag, .bunch, .pack, .can, .block, .slice, .cupGo, .serving:
            return Decimal(1)
        }
    }

    public var isWeightOrVolume: Bool {
        group == .weight || group == .volume
    }

    public func isCompatible(with other: MeasurementUnit) -> Bool {
        group == other.group
    }

    public func toBase(_ quantity: Decimal) -> Decimal {
        quantity * factorToBase
    }

    public func convert(_ quantity: Decimal, to target: MeasurementUnit) -> Decimal? {
        guard isCompatible(with: target) else {
            return nil
        }
        if self == target {
            return quantity
        }
        return toBase(quantity) / target.factorToBase
    }

    public static var groupedForPicker: [(title: String, units: [MeasurementUnit])] {
        [
            (title: "重量", units: [.gram, .kilogram]),
            (title: "体積", units: [.milliliter, .liter, .tablespoon, .teaspoon]),
            (
                title: "個数・その他",
                units: [
                    .piece, .stick, .sheet, .bag, .bunch,
                    .pack, .can, .block, .slice, .cupGo, .serving
                ]
            )
        ]
    }
}

/// Non-numeric ingredient amount descriptors excluded from arithmetic aggregation.
public enum QualitativeAmount: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case toTaste
    case aLittle
    case asDesired

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .toTaste: return "適量"
        case .aLittle: return "少々"
        case .asDesired: return "お好みで"
        }
    }
}

/// Distinguishes numeric ingredient quantities from qualitative descriptors.
public enum AmountKind: String, Codable, Hashable, Sendable {
    case quantified
    case qualitative
}

/// Base yield units for a recipe and target preparation units for a menu plan item.
public enum RecipeBaseUnit: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case gram = "g"
    case kilogram = "kg"
    case serving
    case piece
    case stick
    case sheet
    case pack
    case milliliter = "mL"
    case liter = "L"

    public var id: String { rawValue }

    public var displayName: String {
        measurementUnit.displayName
    }

    public var measurementUnit: MeasurementUnit {
        switch self {
        case .gram: return .gram
        case .kilogram: return .kilogram
        case .serving: return .serving
        case .piece: return .piece
        case .stick: return .stick
        case .sheet: return .sheet
        case .pack: return .pack
        case .milliliter: return .milliliter
        case .liter: return .liter
        }
    }

    public func isCompatible(with other: RecipeBaseUnit) -> Bool {
        measurementUnit.isCompatible(with: other.measurementUnit)
    }

    /// Computes exact scaling multiplier (`target / base`) in the shared base unit.
    public func multiplier(
        targetQuantity: Decimal,
        targetUnit: RecipeBaseUnit,
        baseQuantity: Decimal
    ) throws -> Decimal {
        guard !baseQuantity.isNaN, baseQuantity > .zero else {
            throw CalculationError.nonPositiveBaseQuantity(baseQuantity)
        }
        guard !targetQuantity.isNaN, targetQuantity > .zero else {
            throw CalculationError.nonPositiveTargetQuantity(targetQuantity)
        }
        guard isCompatible(with: targetUnit) else {
            throw CalculationError.incompatibleBaseUnit(
                recipeBaseUnit: self,
                targetUnit: targetUnit
            )
        }

        let baseInBaseUnit = measurementUnit.toBase(baseQuantity)
        let targetInBaseUnit = targetUnit.measurementUnit.toBase(targetQuantity)
        guard baseInBaseUnit > .zero else {
            throw CalculationError.nonPositiveBaseQuantity(baseQuantity)
        }

        return targetInBaseUnit / baseInBaseUnit
    }
}

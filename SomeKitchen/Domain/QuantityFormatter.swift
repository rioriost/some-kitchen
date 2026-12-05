import Foundation

/// Formatting and parsing utilities for `Decimal` quantities in Japanese culinary contexts.
/// Rounding is performed only for presentation, never fed back into domain calculations.
public enum QuantityFormatter: Sendable {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let thousand = Decimal(1000)

    /// Formats a `Decimal` using `.plain` (half-away-from-zero) rounding and trims trailing fractional zeros.
    public static func formatNumber(_ value: Decimal, maxFractionDigits: Int = 2) -> String {
        guard !value.isNaN else {
            return "0"
        }

        let scale = max(0, maxFractionDigits)
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, scale, .plain)

        if rounded == .zero {
            rounded = .zero
        }

        return rounded.formatted(
            Decimal.FormatStyle.number
                .locale(posixLocale)
                .grouping(.never)
                .precision(.fractionLength(0...scale))
        )
    }

    /// Parses user-entered decimal text, supporting Japanese full-width digits, decimal points,
    /// minus signs, and optional valid thousands grouping commas.
    public static func parseDecimal(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        var normalized = trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? trimmed
        normalized = normalized
            .replacingOccurrences(of: "\u{2212}", with: "-")
            .replacingOccurrences(of: "\u{2010}", with: "-")
            .replacingOccurrences(of: "\u{3000}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else {
            return nil
        }

        if normalized.contains(",") {
            guard isValidCommaGroupedNumber(normalized) else {
                return nil
            }
            normalized = normalized.replacingOccurrences(of: ",", with: "")
        }

        guard isValidPlainDecimalSyntax(normalized) else {
            return nil
        }

        guard let parsed = Decimal(string: normalized, locale: posixLocale),
              !parsed.isNaN else {
            return nil
        }
        return parsed
    }

    /// Formats a quantity expressed in `baseUnit` with automatic g↔kg and mL↔L scaling at 1000.
    public static func formatBaseQuantity(
        _ baseValue: Decimal,
        baseUnit: MeasurementUnit,
        maxFractionDigits: Int = 2
    ) -> String {
        let canonicalUnit = baseUnit.baseUnit
        let canonicalValue = baseUnit.toBase(baseValue)
        let magnitude = canonicalValue < .zero ? -canonicalValue : canonicalValue

        switch canonicalUnit {
        case .gram:
            if magnitude >= thousand {
                return formatExact(
                    canonicalValue / thousand,
                    unit: .kilogram,
                    maxFractionDigits: maxFractionDigits
                )
            }
            return formatExact(canonicalValue, unit: .gram, maxFractionDigits: maxFractionDigits)

        case .milliliter:
            if magnitude >= thousand {
                return formatExact(
                    canonicalValue / thousand,
                    unit: .liter,
                    maxFractionDigits: maxFractionDigits
                )
            }
            return formatExact(canonicalValue, unit: .milliliter, maxFractionDigits: maxFractionDigits)

        default:
            return formatExact(canonicalValue, unit: canonicalUnit, maxFractionDigits: maxFractionDigits)
        }
    }

    /// Formats an exact quantity with its unit. Spoon units place the unit before the number (e.g. `"大さじ2"`).
    public static func formatExact(
        _ value: Decimal,
        unit: MeasurementUnit,
        maxFractionDigits: Int = 2
    ) -> String {
        let number = formatNumber(value, maxFractionDigits: maxFractionDigits)
        switch unit {
        case .tablespoon, .teaspoon:
            return "\(unit.displayName)\(number)"
        default:
            return "\(number)\(unit.displayName)"
        }
    }

    /// Formats a recipe yield quantity and unit (e.g. `"1kg"`, `"10食"`, `"5本"`).
    public static func formatRecipeBase(
        _ value: Decimal,
        unit: RecipeBaseUnit,
        maxFractionDigits: Int = 2
    ) -> String {
        formatExact(value, unit: unit.measurementUnit, maxFractionDigits: maxFractionDigits)
    }

    /// Formats a recipe contribution showing both original unit and normalized base equivalent when different.
    /// Example: `"大さじ2（30mL）"`.
    public static func formatContribution(
        originalQuantity: Decimal,
        originalUnit: MeasurementUnit,
        normalizedBaseQuantity: Decimal,
        baseUnit: MeasurementUnit,
        maxFractionDigits: Int = 2
    ) -> String {
        let original = formatExact(
            originalQuantity,
            unit: originalUnit,
            maxFractionDigits: maxFractionDigits
        )
        let normalized = formatBaseQuantity(
            normalizedBaseQuantity,
            baseUnit: baseUnit,
            maxFractionDigits: maxFractionDigits
        )
        if original == normalized {
            return original
        }
        return "\(original)（\(normalized)）"
    }

    /// Formats a pack-rounded purchase quantity, e.g. `"2袋（1kg）"`.
    public static func formatPackPurchase(
        packCount: Int,
        packQuantity: Decimal,
        packUnit: MeasurementUnit,
        totalBaseQuantity: Decimal,
        baseUnit: MeasurementUnit,
        packUnitLabel: String? = nil
    ) -> String {
        let resolvedLabel: String
        if let customLabel = packUnitLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !customLabel.isEmpty {
            resolvedLabel = customLabel
        } else if packUnit.isWeightOrVolume {
            resolvedLabel = "袋"
        } else {
            resolvedLabel = packUnit.displayName
        }

        let totalText = formatBaseQuantity(totalBaseQuantity, baseUnit: baseUnit)
        return "\(packCount)\(resolvedLabel)（\(totalText)）"
    }

    private static func isValidCommaGroupedNumber(_ text: String) -> Bool {
        let pattern = #"^[+-]?\d{1,3}(,\d{3})+(\.\d+)?$"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func isValidPlainDecimalSyntax(_ text: String) -> Bool {
        let pattern = #"^[+-]?(\d+(\.\d*)?|\.\d+)$"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}

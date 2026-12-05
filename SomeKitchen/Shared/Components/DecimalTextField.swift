import Foundation
import SwiftUI

public struct DecimalTextField: View {
    private let label: String
    private let placeholder: String
    private let unitSuffix: String?
    @Binding private var value: Decimal?

    @State private var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        _ label: String,
        value: Binding<Decimal?>,
        placeholder: String = "0",
        unitSuffix: String? = nil
    ) {
        self.label = label
        self._value = value
        self.placeholder = placeholder
        self.unitSuffix = unitSuffix
        self._text = State(initialValue: Self.formatDecimal(value.wrappedValue))
    }

    public init(
        _ label: String,
        value: Binding<Decimal>,
        placeholder: String = "0",
        unitSuffix: String? = nil
    ) {
        self.label = label
        self._value = Binding<Decimal?>(
            get: { value.wrappedValue },
            set: { newValue in
                value.wrappedValue = newValue ?? 0
            }
        )
        self.placeholder = placeholder
        self.unitSuffix = unitSuffix
        self._text = State(initialValue: Self.formatDecimal(value.wrappedValue))
    }

    public var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    Text(label)
                        .foregroundStyle(.primary)
                    inputRow(alignment: .leading)
                }
            } else {
                HStack(spacing: 12) {
                    Text(label)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    inputRow(alignment: .trailing)
                }
            }
        }
        .frame(minHeight: 44)
        .onChange(of: text) { _, newText in
            let normalized = Self.normalizeNumericText(newText)
            if normalized != newText {
                text = normalized
                return
            }
            if normalized.isEmpty {
                value = nil
            } else if let parsed = Self.parseDecimal(from: normalized) {
                value = parsed
            }
        }
        .onChange(of: value) { _, newValue in
            let currentParsed = Self.parseDecimal(from: text)
            if !isFocused || currentParsed != newValue {
                text = Self.formatDecimal(newValue)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused {
                text = Self.formatDecimal(value)
            }
        }
    }

    private func inputRow(alignment: TextAlignment) -> some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(alignment)
                .focused($isFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .accessibilityLabel(label)
                .accessibilityValue(accessibilityValueText)
                .frame(minHeight: 44)

            if let unitSuffix, !unitSuffix.isEmpty {
                Text(unitSuffix)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var accessibilityValueText: String {
        let numberText = text.isEmpty ? "未入力" : text
        if let unitSuffix, !unitSuffix.isEmpty, !text.isEmpty {
            return "\(numberText) \(unitSuffix)"
        }
        return numberText
    }

    nonisolated public static func normalizeNumericText(_ rawText: String) -> String {
        let halfWidth = rawText
            .replacingOccurrences(of: "。", with: ".")
            .applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? rawText
        let replacedDots = halfWidth
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "｡", with: ".")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var result = ""
        var hasDecimalPoint = false
        for character in replacedDots {
            if character.isASCII && character.isNumber {
                result.append(character)
            } else if character == ".", !hasDecimalPoint {
                hasDecimalPoint = true
                result.append(character)
            }
        }
        return result
    }

    nonisolated public static func parseDecimal(from rawText: String) -> Decimal? {
        let normalized = normalizeNumericText(rawText)
        guard !normalized.isEmpty, normalized != "." else { return nil }
        let parseCandidate = normalized.hasPrefix(".") ? "0\(normalized)" : normalized
        guard let decimal = Decimal(string: parseCandidate, locale: Locale(identifier: "en_US_POSIX")),
              !decimal.isNaN,
              decimal >= 0 else {
            return nil
        }
        return decimal
    }

    nonisolated public static func formatDecimal(_ decimal: Decimal?) -> String {
        guard let decimal else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 6
        return formatter.string(from: NSDecimalNumber(decimal: decimal)) ?? "\(decimal)"
    }
}

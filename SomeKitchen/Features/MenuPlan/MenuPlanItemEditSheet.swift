import Foundation
import SwiftData
import SwiftUI

public struct MenuPlanItemEditSheet: View {
    public let item: MenuPlanItemEntity
    public let recipe: RecipeEntity?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var targetQuantity: Decimal?
    @State private var targetUnit: RecipeBaseUnit
    @State private var presentedError: PresentedError?

    private static let quickMultipliers: [(label: String, factor: Decimal)] = [
        ("×0.5", Decimal(string: "0.5") ?? Decimal(1)),
        ("×1", Decimal(1)),
        ("×2", Decimal(2)),
        ("×3", Decimal(3))
    ]

    public init(item: MenuPlanItemEntity, recipe: RecipeEntity?) {
        self.item = item
        self.recipe = recipe
        self._targetQuantity = State(initialValue: item.targetQuantity)

        if let recipe, !recipe.baseUnit.isCompatible(with: item.targetUnit) {
            self._targetUnit = State(initialValue: recipe.baseUnit)
        } else {
            self._targetUnit = State(initialValue: item.targetUnit)
        }
    }

    public var body: some View {
        NavigationStack {
            Form {
                recipeInfoSection
                quantityInputSection
                previewSection
            }
            .navigationTitle("仕込み量を変更")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveChanges()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                    .accessibilityIdentifier("menuPlanItemEdit.saveButton")
                }
            }
            .errorAlert($presentedError)
        }
    }

    // MARK: - Derived Properties

    private var referenceBaseUnit: RecipeBaseUnit {
        recipe?.baseUnit ?? item.targetUnit
    }

    private var compatibleUnits: [RecipeBaseUnit] {
        RecipeBaseUnit.allCases.filter { referenceBaseUnit.isCompatible(with: $0) }
    }

    private var canSave: Bool {
        guard let quantity = targetQuantity,
              !quantity.isNaN,
              quantity > .zero else {
            return false
        }
        return referenceBaseUnit.isCompatible(with: targetUnit)
    }

    private var computedMultiplier: Decimal? {
        guard let recipe,
              let quantity = targetQuantity,
              !quantity.isNaN,
              quantity > .zero else {
            return nil
        }
        return try? recipe.baseUnit.multiplier(
            targetQuantity: quantity,
            targetUnit: targetUnit,
            baseQuantity: recipe.baseQuantity
        )
    }

    // MARK: - Sections

    private var recipeInfoSection: some View {
        Section("対象料理") {
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe?.name ?? item.recipeNameSnapshot)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                if let recipe {
                    Text("基本量: \(QuantityFormatter.formatRecipeBase(recipe.baseQuantity, unit: recipe.baseUnit))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("元のレシピが削除されているため、倍率プレビューは表示できません。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var quantityInputSection: some View {
        Section {
            DecimalTextField(
                "仕込み量",
                value: $targetQuantity,
                placeholder: "例: 2.5",
                unitSuffix: targetUnit.displayName
            )

            RecipeBaseUnitPicker(
                "単位",
                allowedUnits: compatibleUnits,
                selection: $targetUnit
            )

            if let recipe {
                quickMultiplierRow(for: recipe)
            }
        } header: {
            Text("仕込み量と単位")
        } footer: {
            if compatibleUnits.count == 1 {
                Text("レシピの基本単位（\(referenceBaseUnit.displayName)）に合わせて単位が固定されています。")
            } else {
                let unitNames = compatibleUnits.map(\.displayName).joined(separator: "・")
                Text("基本単位と換算できる単位（\(unitNames)）から選択できます。")
            }
        }
    }

    private var previewSection: some View {
        Section("計算プレビュー") {
            if let recipe {
                if let multiplier = computedMultiplier {
                    let baseText = QuantityFormatter.formatRecipeBase(recipe.baseQuantity, unit: recipe.baseUnit)
                    let digits = multiplier < Decimal(string: "0.01") ?? Decimal(0) ? 4 : 2
                    let multiplierText = QuantityFormatter.formatNumber(multiplier, maxFractionDigits: digits)

                    Label(
                        "基本量: \(baseText) → 仕込み倍率: ×\(multiplierText)",
                        systemImage: "scalemass"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("menuPlanItemEdit.multiplierPreview")
                } else {
                    Label("仕込み量は0より大きい数値で入力してください。", systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } else {
                Text("元のレシピが見つからないため、倍率の計算は行えません。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func quickMultiplierRow(for recipe: RecipeEntity) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))

        VStack(alignment: .leading, spacing: 8) {
            Text("倍率ショートカット")
                .font(.caption)
                .foregroundStyle(.secondary)

            layout {
                ForEach(Self.quickMultipliers, id: \.label) { preset in
                    Button {
                        targetUnit = recipe.baseUnit
                        targetQuantity = recipe.baseQuantity * preset.factor
                    } label: {
                        Text(preset.label)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Actions

    private func saveChanges() {
        guard let quantity = targetQuantity else { return }
        do {
            let repository = KitchenRepository(context: modelContext)
            try repository.updateMenuItem(
                item,
                targetQuantity: quantity,
                targetUnit: targetUnit
            )
            appEnvironment.notifyDataDidChange()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }
}

import SwiftData
import SwiftUI

public struct IngredientQuickPickerSheet: View {
    private let onSelect: (IngredientEntity) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var searchText = ""
    @State private var ingredients: [IngredientEntity] = []
    @State private var suppliers: [SupplierEntity] = []

    @State private var isShowingCreateForm = false
    @State private var newName = ""
    @State private var newDefaultUnit: MeasurementUnit = .gram
    @State private var newSupplierID: UUID?
    @State private var newIsStaple = false

    @State private var presentedError: PresentedError?

    public init(onSelect: @escaping (IngredientEntity) -> Void) {
        self.onSelect = onSelect
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredIngredients: [IngredientEntity] {
        guard !trimmedSearchText.isEmpty else {
            return ingredients
        }
        return ingredients.filter { ingredient in
            JapaneseNormalizer.matches(
                query: trimmedSearchText,
                candidates: ingredient.searchableTexts
            )
        }
    }

    private var hasExactNormalizedMatch: Bool {
        let normalizedQuery = JapaneseNormalizer.normalizeForSearch(trimmedSearchText)
        guard !normalizedQuery.isEmpty else { return false }
        return ingredients.contains { ingredient in
            ingredient.searchableTexts.contains { text in
                JapaneseNormalizer.normalizeForSearch(text) == normalizedQuery
            }
        }
    }

    public var body: some View {
        NavigationStack {
            List {
                if isShowingCreateForm {
                    inlineCreateSection
                } else {
                    quickCreateTriggerSection
                }

                existingIngredientsSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("材料を選ぶ")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "食材名・別名で検索"
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") {
                        dismiss()
                    }
                    .accessibilityIdentifier("ingredientPicker.cancelButton")
                }
            }
            .errorAlert($presentedError)
            .onAppear {
                loadData()
            }
        }
    }

    private var quickCreateTriggerSection: some View {
        Section {
            Button {
                if !trimmedSearchText.isEmpty && newName.isEmpty {
                    newName = trimmedSearchText
                }
                isShowingCreateForm = true
            } label: {
                if !trimmedSearchText.isEmpty && !hasExactNormalizedMatch {
                    Label("「\(trimmedSearchText)」を新しい食材として登録", systemImage: "plus.circle.fill")
                } else {
                    Label("新しい食材を作成", systemImage: "plus.circle.fill")
                }
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("ingredientPicker.newIngredientButton")
        }
    }

    private var inlineCreateSection: some View {
        Section("新しい食材を作成") {
            TextField("食材名（例：たまねぎ）", text: $newName)
                .accessibilityIdentifier("ingredientPicker.newNameField")

            MeasurementUnitPicker("既定の単位", selection: $newDefaultUnit)

            Picker("仕入先（任意）", selection: $newSupplierID) {
                Text("未設定").tag(UUID?.none)
                ForEach(suppliers, id: \.id) { supplier in
                    Text(supplier.name).tag(UUID?.some(supplier.id))
                }
            }

            Toggle("常備品（塩・油など）", isOn: $newIsStaple)

            Button {
                createAndSelectIngredient()
            } label: {
                Text("作成してレシピに追加")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
            .accessibilityIdentifier("ingredientPicker.createAndAddButton")

            Button("入力フォームを閉じる", role: .cancel) {
                isShowingCreateForm = false
            }
            .frame(minHeight: 44)
        }
    }

    private var existingIngredientsSection: some View {
        Section {
            if filteredIngredients.isEmpty {
                if trimmedSearchText.isEmpty {
                    Text("登録済みの食材がまだありません。上の「新しい食材を作成」から追加できます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("「\(trimmedSearchText)」に一致する食材は見つかりませんでした。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(filteredIngredients, id: \.id) { ingredient in
                    Button {
                        onSelect(ingredient)
                        dismiss()
                    } label: {
                        IngredientPickerRow(ingredient: ingredient)
                    }
                    .tint(.primary)
                }
            }
        } header: {
            Text(trimmedSearchText.isEmpty ? "登録済みの食材" : "検索結果（\(filteredIngredients.count)件）")
        }
    }

    private func loadData() {
        let repository = KitchenRepository(context: modelContext)
        do {
            ingredients = try repository.fetchIngredients()
            suppliers = try repository.fetchSuppliers()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func createAndSelectIngredient() {
        let repository = KitchenRepository(context: modelContext)
        let selectedSupplier = newSupplierID.flatMap { id in
            suppliers.first(where: { $0.id == id })
        }

        do {
            let created = try repository.createIngredient(
                name: newName,
                defaultUnit: newDefaultUnit,
                defaultSupplier: selectedSupplier,
                isStaple: newIsStaple
            )
            appEnvironment.notifyDataDidChange()
            onSelect(created)
            dismiss()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }
}

private struct IngredientPickerRow: View {
    let ingredient: IngredientEntity

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    nameAndAliases
                    metadataLine
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    nameAndAliases
                    Spacer(minLength: 8)
                    metadataLine
                }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var nameAndAliases: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(ingredient.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)

                if ingredient.isStaple {
                    Text("常備品")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color(uiColor: .secondarySystemFill))
                        )
                }
            }

            if !ingredient.aliases.isEmpty {
                Text("別名: \(ingredient.aliases.joined(separator: "・"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var metadataLine: some View {
        VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            Text("単位: \(ingredient.defaultUnit.displayName)")
                .font(.subheadline)
                .foregroundStyle(.primary)

            Text(ingredient.defaultSupplier?.name ?? "仕入先未設定")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

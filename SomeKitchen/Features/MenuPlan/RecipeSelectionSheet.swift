import Foundation
import SwiftData
import SwiftUI

public struct RecipeSelectionSheet: View {
    public let businessDate: BusinessDate
    public let existingRecipeIDs: Set<UUID>
    public let onAdded: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query
    private var allRecipes: [RecipeEntity]

    @State private var searchText = ""
    @State private var selectedOrder: [UUID] = []
    @State private var duplicateRecipeNames: [String] = []
    @State private var isShowingDuplicateDialog = false
    @State private var presentedError: PresentedError?

    public init(
        businessDate: BusinessDate,
        existingRecipeIDs: Set<UUID> = [],
        onAdded: (() -> Void)? = nil
    ) {
        self.businessDate = businessDate
        self.existingRecipeIDs = existingRecipeIDs
        self.onAdded = onAdded
    }

    public var body: some View {
        NavigationStack {
            Group {
                if activeRecipes.isEmpty {
                    EmptyStateView(
                        title: "追加できるレシピがありません",
                        message: "先に「レシピ」タブから料理を登録してください。",
                        systemImage: "book"
                    )
                } else if filteredRecipes.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List(filteredRecipes) { recipe in
                        Button {
                            toggleSelection(for: recipe.id)
                        } label: {
                            RecipeSelectionRow(
                                recipe: recipe,
                                isSelected: selectedIDSet.contains(recipe.id),
                                isAlreadyInPlan: existingRecipeIDs.contains(recipe.id)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("料理を追加")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "料理名・材料・カテゴリで検索"
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmButtonTitle) {
                        handleConfirmAdd()
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedOrder.isEmpty)
                    .accessibilityIdentifier("recipeSelection.confirmAddButton")
                }
            }
            .confirmationDialog(
                "すでに追加されている料理があります",
                isPresented: $isShowingDuplicateDialog,
                titleVisibility: .visible
            ) {
                Button("既存行の数量を増やす") {
                    commitSelection(duplicateMode: .incrementExisting)
                }
                Button("別の行として追加") {
                    commitSelection(duplicateMode: .separateRow)
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text(duplicateDialogMessage)
            }
            .errorAlert($presentedError)
        }
    }

    // MARK: - Derived Data

    private var selectedIDSet: Set<UUID> {
        Set(selectedOrder)
    }

    private var confirmButtonTitle: String {
        selectedOrder.isEmpty ? "追加" : "追加（\(selectedOrder.count)品）"
    }

    private var activeRecipes: [RecipeEntity] {
        allRecipes
            .filter { !$0.isArchived }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var filteredRecipes: [RecipeEntity] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return activeRecipes
        }
        return activeRecipes.filter { recipe in
            JapaneseNormalizer.matches(
                query: trimmed,
                candidates: searchableCandidates(for: recipe)
            )
        }
    }

    private var duplicateDialogMessage: String {
        let preview = duplicateRecipeNames.prefix(5).map { "「\($0)」" }.joined(separator: "・")
        let suffix = duplicateRecipeNames.count > 5
            ? "ほか\(duplicateRecipeNames.count - 5)品"
            : ""
        return "\(preview)\(suffix)はこの日のメニューにすでに登録されています。追加方法を選択してください。"
    }

    // MARK: - Actions

    private func toggleSelection(for recipeID: UUID) {
        if let index = selectedOrder.firstIndex(of: recipeID) {
            selectedOrder.remove(at: index)
        } else {
            selectedOrder.append(recipeID)
        }
    }

    private func handleConfirmAdd() {
        let chosenRecipes = resolveSelectedRecipes()
        guard !chosenRecipes.isEmpty else { return }

        let repository = KitchenRepository(context: modelContext)
        let currentPlan = repository.fetchMenuPlan(for: businessDate)
        let duplicates = chosenRecipes.filter { recipe in
            if let currentPlan {
                return repository.existingMenuItem(recipeID: recipe.id, in: currentPlan) != nil
            }
            return existingRecipeIDs.contains(recipe.id)
        }

        if duplicates.isEmpty {
            commitSelection(duplicateMode: .incrementExisting)
        } else {
            duplicateRecipeNames = duplicates.map(\.name)
            isShowingDuplicateDialog = true
        }
    }

    private func commitSelection(duplicateMode: DuplicateRecipeMode) {
        let chosenRecipes = resolveSelectedRecipes()
        guard !chosenRecipes.isEmpty else { return }

        do {
            let repository = KitchenRepository(context: modelContext)
            let plan = try repository.fetchOrCreateMenuPlan(for: businessDate)
            for recipe in chosenRecipes {
                try repository.addRecipe(
                    recipe,
                    to: plan,
                    duplicateMode: duplicateMode
                )
            }
            appEnvironment.notifyDataDidChange()
            onAdded?()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func resolveSelectedRecipes() -> [RecipeEntity] {
        let lookup = Dictionary(uniqueKeysWithValues: activeRecipes.map { ($0.id, $0) })
        return selectedOrder.compactMap { lookup[$0] }
    }

    private func searchableCandidates(for recipe: RecipeEntity) -> [String] {
        var candidates: [String] = [recipe.name, recipe.notes]
        if let categoryName = recipe.category?.name {
            candidates.append(categoryName)
        }
        for row in recipe.ingredients {
            if let ingredient = row.ingredient {
                candidates.append(contentsOf: ingredient.searchableTexts)
            }
            if !row.note.isEmpty {
                candidates.append(row.note)
            }
        }
        return candidates
    }
}

// MARK: - Selection Row Subview

private struct RecipeSelectionRow: View {
    let recipe: RecipeEntity
    let isSelected: Bool
    let isAlreadyInPlan: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        recipeTitle
                        alreadyInPlanBadge
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        recipeTitle
                        Spacer(minLength: 4)
                        alreadyInPlanBadge
                    }
                }

                Text(subtitleText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if recipe.ingredients.isEmpty {
                    Label("材料未登録（下書き）", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSelected ? "選択済み" : "未選択")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var recipeTitle: some View {
        Text(recipe.name)
            .font(.headline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var alreadyInPlanBadge: some View {
        if isAlreadyInPlan {
            Text("追加済み")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color(uiColor: .tertiarySystemFill))
                )
        }
    }

    private var subtitleText: String {
        let baseText = "基本量: \(QuantityFormatter.formatRecipeBase(recipe.baseQuantity, unit: recipe.baseUnit))"
        if let categoryName = recipe.category?.name, !categoryName.isEmpty {
            return "\(categoryName) ・ \(baseText)"
        }
        return baseText
    }
}

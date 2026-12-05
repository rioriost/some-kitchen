import Foundation
import SwiftData
import SwiftUI

public struct MenuTemplateSheet: View {
    public let businessDate: BusinessDate
    public let onApplied: ((Int) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query(sort: [SortDescriptor(\MenuTemplateEntity.updatedAt, order: .reverse)])
    private var templates: [MenuTemplateEntity]

    @Query
    private var recipes: [RecipeEntity]

    @State private var templatePendingDeletion: MenuTemplateEntity?
    @State private var partialApplyMessage: String?
    @State private var presentedError: PresentedError?

    public init(
        businessDate: BusinessDate,
        onApplied: ((Int) -> Void)? = nil
    ) {
        self.businessDate = businessDate
        self.onApplied = onApplied
    }

    public var body: some View {
        NavigationStack {
            Group {
                if templates.isEmpty {
                    EmptyStateView(
                        title: "メニューセットがありません",
                        message: "よく使う組み合わせを営業日メニューから「この日をセット保存」で登録できます。",
                        systemImage: "square.stack"
                    )
                } else {
                    List {
                        Section {
                            ForEach(templates) { template in
                                Button {
                                    applyTemplate(template)
                                } label: {
                                    MenuTemplateRow(
                                        template: template,
                                        recipesByID: recipesByID
                                    )
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        templatePendingDeletion = template
                                    } label: {
                                        Label("削除", systemImage: "trash")
                                    }
                                }
                            }
                        } footer: {
                            Text("セットをタップすると、\(businessDate.formattedJapanese())のメニューに追加されます。")
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("メニューセット")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", role: .cancel) {
                        dismiss()
                    }
                }
            }
            .confirmationDialog(
                "メニューセットを削除しますか？",
                isPresented: Binding(
                    get: { templatePendingDeletion != nil },
                    set: { isPresented in
                        if !isPresented {
                            templatePendingDeletion = nil
                        }
                    }
                ),
                titleVisibility: .visible,
                presenting: templatePendingDeletion
            ) { template in
                Button("削除", role: .destructive) {
                    deleteTemplate(template)
                }
                Button("キャンセル", role: .cancel) {
                    templatePendingDeletion = nil
                }
            } message: { template in
                Text("「\(template.name)」を削除します。この操作は取り消せません。")
            }
            .alert(
                "メニューセットを適用しました",
                isPresented: Binding(
                    get: { partialApplyMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            partialApplyMessage = nil
                        }
                    }
                )
            ) {
                Button("OK") {
                    partialApplyMessage = nil
                    dismiss()
                }
            } message: {
                Text(partialApplyMessage ?? "")
            }
            .errorAlert($presentedError)
        }
    }

    // MARK: - Derived Properties

    private var recipesByID: [UUID: RecipeEntity] {
        Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
    }

    // MARK: - Actions

    private func applyTemplate(_ template: MenuTemplateEntity) {
        do {
            let repository = KitchenRepository(context: modelContext)
            let plan = try repository.fetchOrCreateMenuPlan(for: businessDate)
            let totalCount = template.sortedItems.count
            let appliedCount = try repository.applyMenuTemplate(template, to: plan)

            if appliedCount == 0 {
                presentedError = PresentedError(
                    title: "追加できる料理がありません",
                    message: "このセットに含まれる料理はすべてアーカイブまたは削除されています。",
                    recoverySuggestion: "レシピのアーカイブを解除するか、新しいメニューセットを作成してください。"
                )
                return
            }

            appEnvironment.notifyDataDidChange()
            onApplied?(appliedCount)

            let skippedCount = totalCount - appliedCount
            if skippedCount > 0 {
                partialApplyMessage = "\(appliedCount)品をメニューに追加しました（アーカイブまたは削除済みの\(skippedCount)品はスキップされました）。"
            } else {
                dismiss()
            }
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func deleteTemplate(_ template: MenuTemplateEntity) {
        do {
            let repository = KitchenRepository(context: modelContext)
            try repository.deleteMenuTemplate(template)
            templatePendingDeletion = nil
            appEnvironment.notifyDataDidChange()
        } catch {
            templatePendingDeletion = nil
            presentedError = PresentedError(error: error)
        }
    }
}

// MARK: - Template Row Subview

private struct MenuTemplateRow: View {
    let template: MenuTemplateEntity
    let recipesByID: [UUID: RecipeEntity]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let items = template.sortedItems
        VStack(alignment: .leading, spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    templateNameText
                    dishCountText(count: items.count)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    templateNameText
                    Spacer(minLength: 8)
                    dishCountText(count: items.count)
                }
            }

            if !items.isEmpty {
                Text(dishPreviewText(items: items))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let unavailableCount = unavailableDishCount(items: items)
            if unavailableCount > 0 {
                Label(
                    "アーカイブ・削除済みの料理が\(unavailableCount)品含まれます",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("タップしてこの日のメニューに追加")
    }

    private var templateNameText: some View {
        Text(template.name)
            .font(.headline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func dishCountText(count: Int) -> some View {
        Text("\(count)品")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
    }

    private func dishPreviewText(items: [MenuTemplateItemEntity]) -> String {
        let names = items.map { item in
            recipesByID[item.recipeID]?.name ?? item.recipeNameSnapshot
        }
        let prefix = names.prefix(4).joined(separator: "・")
        if names.count > 4 {
            return "\(prefix) ほか\(names.count - 4)品"
        }
        return prefix
    }

    private func unavailableDishCount(items: [MenuTemplateItemEntity]) -> Int {
        items.filter { item in
            guard let recipe = recipesByID[item.recipeID] else { return true }
            return recipe.isArchived
        }.count
    }
}

// MARK: - Save Menu Template Sheet

public struct SaveMenuTemplateSheet: View {
    public let plan: MenuPlanEntity
    public let onSaved: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var templateName = ""
    @State private var presentedError: PresentedError?
    @FocusState private var isNameFocused: Bool

    public init(
        plan: MenuPlanEntity,
        onSaved: (() -> Void)? = nil
    ) {
        self.plan = plan
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("セット名") {
                    TextField("例: 平日定番セット", text: $templateName)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            if canSave {
                                saveTemplate()
                            }
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("saveTemplate.nameField")
                }

                Section {
                    ForEach(saveableItems) { item in
                        itemPreviewRow(item)
                    }
                } header: {
                    Text("保存する料理（\(saveableItems.count)品）")
                } footer: {
                    if excludedCount > 0 {
                        Text("元のレシピが削除されている\(excludedCount)品はセットに含まれません。")
                    }
                }
            }
            .navigationTitle("メニューセットを保存")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveTemplate()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                    .accessibilityIdentifier("saveTemplate.saveButton")
                }
            }
            .onAppear {
                isNameFocused = true
            }
            .errorAlert($presentedError)
        }
    }

    // MARK: - Derived Properties

    private var saveableItems: [MenuPlanItemEntity] {
        plan.sortedItems.filter { $0.recipeID != nil }
    }

    private var excludedCount: Int {
        plan.sortedItems.count - saveableItems.count
    }

    private var canSave: Bool {
        !templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !saveableItems.isEmpty
    }

    // MARK: - Subviews

    @ViewBuilder
    private func itemPreviewRow(_ item: MenuPlanItemEntity) -> some View {
        let quantityText = QuantityFormatter.formatRecipeBase(item.targetQuantity, unit: item.targetUnit)
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.recipeNameSnapshot)
                    .font(.body)
                Text(quantityText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
        } else {
            HStack(spacing: 8) {
                Text(item.recipeNameSnapshot)
                    .font(.body)
                Spacer(minLength: 8)
                Text(quantityText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
        }
    }

    // MARK: - Actions

    private func saveTemplate() {
        do {
            let repository = KitchenRepository(context: modelContext)
            try repository.saveMenuTemplate(name: templateName, from: plan)
            appEnvironment.notifyDataDidChange()
            onSaved?()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }
}

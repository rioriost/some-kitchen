import SwiftData
import SwiftUI

// swiftlint:disable:next inclusive_language
public struct IngredientMasterView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query private var allIngredients: [IngredientEntity]
    @Query private var allSuppliers: [SupplierEntity]

    @State private var searchText: String = ""
    @State private var editorMode: EditorMode?
    @State private var pendingDeleteIngredient: IngredientEntity?
    @State private var inUseConflict: InUseConflict?
    @State private var mergeSourceIngredient: IngredientEntity?
    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        Group {
            if allIngredients.isEmpty {
                EmptyStateView(
                    title: "食材がまだありません",
                    message: "右上の「＋」からよく使う食材を登録しておくと、レシピ作成や仕入先別の買い物集計がスムーズになります。",
                    systemImage: "carrot",
                    actionTitle: "食材を追加",
                    actionSystemImage: "plus"
                ) {
                    editorMode = .create
                }
            } else if filteredIngredients.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List {
                    ForEach(filteredIngredients, id: \.id) { ingredient in
                        IngredientRow(ingredient: ingredient) {
                            editorMode = .edit(ingredient)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                handleDeleteTap(ingredient)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }

                            if allIngredients.count > 1 {
                                Button {
                                    mergeSourceIngredient = ingredient
                                } label: {
                                    Label("統合", systemImage: "arrow.triangle.merge")
                                }
                                .tint(.indigo)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("食材管理")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "品名や別名で検索")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editorMode = .create
                } label: {
                    Label("食材を追加", systemImage: "plus")
                }
                .accessibilityIdentifier("ingredients.addButton")
            }
        }
        .sheet(item: $editorMode) { mode in
            IngredientEditorSheet(mode: mode, suppliers: sortedSuppliers)
        }
        .sheet(item: $mergeSourceIngredient) { source in
            IngredientMergeSheet(
                source: source,
                candidates: sortedIngredients.filter { $0.id != source.id }
            )
        }
        .confirmationDialog(
            "食材を削除しますか？",
            isPresented: Binding(
                get: { pendingDeleteIngredient != nil },
                set: { if !$0 { pendingDeleteIngredient = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteIngredient
        ) { ingredient in
            Button("「\(ingredient.name)」を削除", role: .destructive) {
                pendingDeleteIngredient = nil
                attemptDelete(ingredient, afterConfirmationDismissal: true)
            }
            Button("キャンセル", role: .cancel) { pendingDeleteIngredient = nil }
        } message: { ingredient in
            Text("「\(ingredient.name)」を食材マスターから削除します。")
        }
        .alert(
            "使用中のため削除できません",
            isPresented: Binding(
                get: { inUseConflict != nil },
                set: { if !$0 { inUseConflict = nil } }
            ),
            presenting: inUseConflict
        ) { conflict in
            Button("別の食材に統合する") {
                inUseConflict = nil
                mergeSourceIngredient = conflict.ingredient
            }
            Button("キャンセル", role: .cancel) { inUseConflict = nil }
        } message: { conflict in
            Text(conflict.message)
        }
        .errorAlert($presentedError)
    }

    private var sortedSuppliers: [SupplierEntity] {
        allSuppliers.sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var sortedIngredients: [IngredientEntity] {
        allIngredients.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            if order != .orderedSame {
                return order == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private var filteredIngredients: [IngredientEntity] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return sortedIngredients
        }
        return sortedIngredients.filter { ingredient in
            JapaneseNormalizer.matches(query: searchText, candidates: ingredient.searchableTexts)
        }
    }

    private func handleDeleteTap(_ ingredient: IngredientEntity) {
        if !ingredient.recipeIngredients.isEmpty {
            attemptDelete(ingredient, afterConfirmationDismissal: false)
        } else {
            pendingDeleteIngredient = ingredient
        }
    }

    private func attemptDelete(_ ingredient: IngredientEntity, afterConfirmationDismissal: Bool) {
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.deleteIngredient(ingredient)
            appEnvironment.notifyDataDidChange()
        } catch RepositoryError.ingredientInUse(let recipeNames) {
            let conflict = InUseConflict(ingredient: ingredient, recipeNames: recipeNames)
            if afterConfirmationDismissal {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    inUseConflict = conflict
                }
            } else {
                inUseConflict = conflict
            }
        } catch {
            presentedError = PresentedError(error: error, title: "削除できませんでした")
        }
    }
}

private extension IngredientMasterView {
    enum EditorMode: Identifiable {
        case create
        case edit(IngredientEntity)

        var id: String {
            switch self {
            case .create: return "create"
            case .edit(let ingredient): return ingredient.id.uuidString
            }
        }
    }

    struct InUseConflict: Identifiable {
        let id = UUID()
        let ingredient: IngredientEntity
        let recipeNames: [String]

        var message: String {
            let preview = recipeNames.prefix(5).map { "「\($0)」" }.joined(separator: "・")
            let recipeText: String
            if recipeNames.isEmpty {
                recipeText = "登録済みのレシピ"
            } else if recipeNames.count > 5 {
                recipeText = "\(preview) ほか\(recipeNames.count - 5)件のレシピ"
            } else {
                recipeText = preview
            }
            return "「\(ingredient.name)」は\(recipeText)で使用されているため削除できません。別の食材に統合すると、参照を引き継いで削除できます。"
        }
    }
}

// MARK: - Ingredient Row

private struct IngredientRow: View {
    let ingredient: IngredientEntity
    let onTap: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                headerView

                if !ingredient.aliases.isEmpty {
                    Text("別名: \(ingredient.aliases.joined(separator: "・"))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                metadataView
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("タップして食材を編集")
    }

    @ViewBuilder
    private var headerView: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(ingredient.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                if ingredient.isStaple {
                    stapleBadge
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(ingredient.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if ingredient.isStaple {
                    stapleBadge
                }
            }
        }
    }

    @ViewBuilder
    private var metadataView: some View {
        let supplierName = ingredient.defaultSupplier?.name ?? "未分類"
        let unitName = ingredient.defaultUnit.displayName
        let packText = packBadgeText

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text("既定単位: \(unitName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text("仕入先: \(supplierName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let packText {
                    packBadge(packText)
                }
            }
        } else {
            HStack(spacing: 8) {
                Label(unitName, systemImage: "scalemass")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text("・")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)

                Label(supplierName, systemImage: "storefront")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let packText {
                    Spacer(minLength: 4)
                    packBadge(packText)
                }
            }
        }
    }

    private var packBadgeText: String? {
        guard let quantity = ingredient.purchasePackQuantity else { return nil }
        let unit = ingredient.purchasePackUnit ?? ingredient.defaultUnit
        return "\(QuantityFormatter.formatExact(quantity, unit: unit))入り"
    }

    private var stapleBadge: some View {
        Text("常備品")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.14), in: Capsule())
            .foregroundStyle(Color.accentColor)
    }

    private func packBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color(uiColor: .secondarySystemFill), in: Capsule())
            .foregroundStyle(.primary)
    }
}

// MARK: - Ingredient Editor Sheet

private struct IngredientEditorSheet: View {
    let mode: IngredientMasterView.EditorMode
    let suppliers: [SupplierEntity]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var name: String
    @State private var aliasesText: String
    @State private var defaultUnit: MeasurementUnit
    @State private var selectedSupplierID: UUID?
    @State private var hasPackSetting: Bool
    @State private var packQuantity: Decimal?
    @State private var packUnit: MeasurementUnit
    @State private var isStaple: Bool
    @State private var presentedError: PresentedError?

    init(mode: IngredientMasterView.EditorMode, suppliers: [SupplierEntity]) {
        self.mode = mode
        self.suppliers = suppliers

        switch mode {
        case .create:
            _name = State(initialValue: "")
            _aliasesText = State(initialValue: "")
            _defaultUnit = State(initialValue: .gram)
            _selectedSupplierID = State(initialValue: nil)
            _hasPackSetting = State(initialValue: false)
            _packQuantity = State(initialValue: nil)
            _packUnit = State(initialValue: .gram)
            _isStaple = State(initialValue: false)
        case .edit(let ingredient):
            let resolvedDefaultUnit = ingredient.defaultUnit
            let hasPack = ingredient.purchasePackQuantity != nil
            _name = State(initialValue: ingredient.name)
            _aliasesText = State(initialValue: ingredient.aliases.joined(separator: "、"))
            _defaultUnit = State(initialValue: resolvedDefaultUnit)
            _selectedSupplierID = State(initialValue: ingredient.defaultSupplier?.id)
            _hasPackSetting = State(initialValue: hasPack)
            _packQuantity = State(initialValue: ingredient.purchasePackQuantity)
            _packUnit = State(initialValue: ingredient.purchasePackUnit ?? resolvedDefaultUnit)
            _isStaple = State(initialValue: ingredient.isStaple)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                basicInfoSection
                packSettingSection
                stapleSection
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                    .accessibilityIdentifier("ingredientEditor.cancelButton")
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("ingredientEditor.saveButton")
                }
            }
            .onChange(of: defaultUnit) { _, newUnit in
                if !hasPackSetting {
                    packUnit = newUnit
                }
            }
            .onChange(of: hasPackSetting) { _, enabled in
                if enabled && !defaultUnit.isCompatible(with: packUnit) {
                    packUnit = defaultUnit
                }
            }
            .errorAlert($presentedError)
        }
    }

    private var navigationTitle: String {
        switch mode {
        case .create: return "食材を追加"
        case .edit: return "食材を編集"
        }
    }

    private var basicInfoSection: some View {
        Section {
            TextField("品名（例：にんじん）", text: $name)
                .accessibilityIdentifier("ingredientEditor.nameField")

            TextField("別名（読点または改行区切りで複数登録可）", text: $aliasesText, axis: .vertical)
                .lineLimit(2...4)
                .accessibilityIdentifier("ingredientEditor.aliasesField")

            MeasurementUnitPicker("既定単位", selection: $defaultUnit)
                .accessibilityIdentifier("ingredientEditor.defaultUnitPicker")

            Picker("既定仕入先", selection: $selectedSupplierID) {
                Text("未分類").tag(UUID?.none)
                ForEach(suppliers, id: \.id) { supplier in
                    Text(supplier.name).tag(UUID?.some(supplier.id))
                }
            }
            .accessibilityIdentifier("ingredientEditor.supplierPicker")
        } header: {
            Text("基本情報")
        } footer: {
            Text("別名は「人参、ニンジン」のように読点や改行で区切って複数登録でき、検索時に候補へ表示されます。")
        }
    }

    private var packSettingSection: some View {
        Section {
            Toggle("購入パック設定", isOn: $hasPackSetting)
                .accessibilityIdentifier("ingredientEditor.packToggle")

            if hasPackSetting {
                DecimalTextField(
                    "パック数量",
                    value: $packQuantity,
                    placeholder: "例：500",
                    unitSuffix: packUnit.displayName
                )
                .accessibilityIdentifier("ingredientEditor.packQuantityField")

                MeasurementUnitPicker("パック単位", selection: $packUnit)
                    .accessibilityIdentifier("ingredientEditor.packUnitPicker")

                if !defaultUnit.isCompatible(with: packUnit) {
                    Label(
                        "既定単位（\(defaultUnit.displayName)）と換算できる単位を選択してください。",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.footnote)
                    .foregroundStyle(.orange)
                }
            }
        } header: {
            Text("購入単位・パック切り上げ")
        } footer: {
            Text("設定すると、買い物リストで不足分を1パック単位に切り上げて購入数を案内します（例：500g入りなら700g不足で2袋）。")
        }
    }

    private var stapleSection: some View {
        Section {
            Toggle("常備品", isOn: $isStaple)
                .accessibilityIdentifier("ingredientEditor.stapleToggle")
        } footer: {
            Text("醤油・塩・油など常時ストックしている食材をオンにします。")
        }
    }

    private func save() {
        let parsedAliases = Self.parseAliases(from: aliasesText)
        let resolvedPackQty: Decimal? = hasPackSetting ? packQuantity : nil
        let resolvedPackUnit: MeasurementUnit? = hasPackSetting ? packUnit : nil

        do {
            _ = try RecipeValidator.validateNonEmptyName(name, field: "品名")
            try RecipeValidator.validatePackSetting(
                packQuantity: resolvedPackQty,
                packUnit: resolvedPackUnit,
                defaultUnit: defaultUnit
            )

            let repository = KitchenRepository(context: modelContext)
            let supplier = selectedSupplierID.flatMap { targetID in
                suppliers.first { $0.id == targetID }
            }

            switch mode {
            case .create:
                _ = try repository.createIngredient(
                    name: name,
                    aliases: parsedAliases,
                    defaultUnit: defaultUnit,
                    defaultSupplier: supplier,
                    purchasePackQuantity: resolvedPackQty,
                    purchasePackUnit: resolvedPackUnit,
                    isStaple: isStaple
                )
            case .edit(let ingredient):
                try repository.updateIngredient(
                    ingredient,
                    name: name,
                    aliases: parsedAliases,
                    defaultUnit: defaultUnit,
                    defaultSupplier: supplier,
                    purchasePackQuantity: resolvedPackQty,
                    purchasePackUnit: resolvedPackUnit,
                    isStaple: isStaple
                )
            }

            appEnvironment.notifyDataDidChange()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error, title: "食材を保存できませんでした")
        }
    }

    static func parseAliases(from rawText: String) -> [String] {
        let separators = CharacterSet(charactersIn: "、,，\n\r")
        return rawText
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

// MARK: - Ingredient Merge Sheet

private struct IngredientMergeSheet: View {
    let source: IngredientEntity
    let candidates: [IngredientEntity]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var searchText: String = ""
    @State private var selectedTargetID: UUID?
    @State private var isConfirmingMerge: Bool = false
    @State private var presentedError: PresentedError?

    var body: some View {
        NavigationStack {
            Group {
                if candidates.isEmpty {
                    EmptyStateView(
                        title: "統合先の食材がありません",
                        message: "統合するには別の食材が1件以上必要です。先に統合先となる食材を登録するか、各レシピから外してください。",
                        systemImage: "arrow.triangle.merge"
                    )
                } else if filteredCandidates.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List {
                        Section {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.name)
                                    .font(.headline)
                                Text("この食材を使用するレシピと買い物項目を統合先へ付け替え、元の食材は削除されます。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        } header: {
                            Text("統合元（削除される食材）")
                        }

                        Section("統合先の食材を選択") {
                            ForEach(filteredCandidates, id: \.id) { candidate in
                                Button {
                                    selectedTargetID = candidate.id
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(candidate.name)
                                                .font(.body)
                                                .foregroundStyle(.primary)
                                            Text(
                                                "\(candidate.defaultUnit.displayName) ・ \(candidate.defaultSupplier?.name ?? "未分類")"
                                            )
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if selectedTargetID == candidate.id {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Color.accentColor)
                                                .fontWeight(.semibold)
                                        }
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selectedTargetID == candidate.id ? .isSelected : [])
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("食材を統合")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "統合先の食材を検索")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("統合する") { isConfirmingMerge = true }
                        .fontWeight(.semibold)
                        .disabled(selectedTarget == nil)
                        .accessibilityIdentifier("ingredientMerge.confirmButton")
                }
            }
            .alert(
                "食材を統合しますか？",
                isPresented: $isConfirmingMerge,
                presenting: selectedTarget
            ) { target in
                Button("統合して元を削除", role: .destructive) { performMerge(into: target) }
                Button("キャンセル", role: .cancel) {}
            } message: { target in
                Text(
                    "「\(source.name)」を「\(target.name)」に統合します。"
                    + "使用中のレシピと買い物リストは「\(target.name)」へ付け替わり、「\(source.name)」は別名として引き継がれます。"
                )
            }
            .errorAlert($presentedError)
        }
    }

    private var filteredCandidates: [IngredientEntity] {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return candidates
        }
        return candidates.filter { ingredient in
            JapaneseNormalizer.matches(query: searchText, candidates: ingredient.searchableTexts)
        }
    }

    private var selectedTarget: IngredientEntity? {
        guard let selectedTargetID else { return nil }
        return candidates.first { $0.id == selectedTargetID }
    }

    private func performMerge(into target: IngredientEntity) {
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.mergeIngredient(source, into: target)
            appEnvironment.notifyDataDidChange()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error, title: "食材を統合できませんでした")
        }
    }
}

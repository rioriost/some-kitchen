import SwiftData
import SwiftUI

// MARK: - Category Master View

// swiftlint:disable:next inclusive_language
public struct CategoryMasterView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query private var allCategories: [CategoryEntity]

    @State private var isShowingAddAlert: Bool = false
    @State private var newCategoryName: String = ""
    @State private var renamingCategory: CategoryEntity?
    @State private var renameText: String = ""
    @State private var pendingDeleteCategory: CategoryEntity?
    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        Group {
            if sortedCategories.isEmpty {
                EmptyStateView(
                    title: "カテゴリがありません",
                    message: "「惣菜」「弁当」「副菜」などを登録すると、レシピを整理しやすくなります。",
                    systemImage: "folder",
                    actionTitle: "カテゴリを追加",
                    actionSystemImage: "plus"
                ) {
                    newCategoryName = ""
                    isShowingAddAlert = true
                }
            } else {
                List {
                    Section {
                        ForEach(sortedCategories, id: \.id) { category in
                            Button {
                                renamingCategory = category
                                renameText = category.name
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(category.name)
                                            .font(.body)
                                            .foregroundStyle(.primary)
                                        Text("\(category.recipes.count)件のレシピ")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "pencil")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("タップしてカテゴリ名を変更")
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingDeleteCategory = category
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }

                                Button {
                                    renamingCategory = category
                                    renameText = category.name
                                } label: {
                                    Label("名称変更", systemImage: "pencil")
                                }
                                .tint(.accentColor)
                            }
                        }
                        .onMove(perform: moveCategories)
                    } footer: {
                        Text("項目をタップすると名称を変更できます。右上の「編集」から表示順の並べ替えも可能です。")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("カテゴリ管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !sortedCategories.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    newCategoryName = ""
                    isShowingAddAlert = true
                } label: {
                    Label("カテゴリを追加", systemImage: "plus")
                }
                .accessibilityIdentifier("categories.addButton")
            }
        }
        .alert("カテゴリを追加", isPresented: $isShowingAddAlert) {
            TextField("カテゴリ名（例：惣菜）", text: $newCategoryName)
            Button("キャンセル", role: .cancel) {
                newCategoryName = ""
            }
            Button("追加") {
                addCategory()
            }
            .disabled(newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("新しいカテゴリ名を入力してください。")
        }
        .alert(
            "カテゴリ名を変更",
            isPresented: Binding(
                get: { renamingCategory != nil },
                set: { isPresented in
                    if !isPresented {
                        renamingCategory = nil
                    }
                }
            ),
            presenting: renamingCategory
        ) { category in
            TextField("カテゴリ名", text: $renameText)
            Button("キャンセル", role: .cancel) {
                renamingCategory = nil
            }
            Button("保存") {
                renameCategory(category)
            }
            .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { category in
            Text("「\(category.name)」の新しい名称を入力してください。")
        }
        .confirmationDialog(
            "カテゴリを削除しますか？",
            isPresented: Binding(
                get: { pendingDeleteCategory != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingDeleteCategory = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteCategory
        ) { category in
            Button("「\(category.name)」を削除", role: .destructive) {
                pendingDeleteCategory = nil
                deleteCategory(category)
            }
            Button("キャンセル", role: .cancel) {
                pendingDeleteCategory = nil
            }
        } message: { category in
            let count = category.recipes.count
            if count > 0 {
                Text("このカテゴリに属する\(count)件のレシピは「未分類」になります。レシピ自体は削除されません。")
            } else {
                Text("削除してもレシピ自体は削除されません（該当レシピがある場合は「未分類」になります）。")
            }
        }
        .errorAlert($presentedError)
    }

    private var sortedCategories: [CategoryEntity] {
        allCategories.sorted { lhs, rhs in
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

    private func addCategory() {
        let nameToCreate = newCategoryName
        newCategoryName = ""
        let repository = KitchenRepository(context: modelContext)
        do {
            _ = try repository.createCategory(name: nameToCreate)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "カテゴリを追加できませんでした")
        }
    }

    private func renameCategory(_ category: CategoryEntity) {
        let updatedName = renameText
        renamingCategory = nil
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.renameCategory(category, name: updatedName)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "カテゴリ名を変更できませんでした")
        }
    }

    private func deleteCategory(_ category: CategoryEntity) {
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.deleteCategory(category)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "カテゴリを削除できませんでした")
        }
    }

    private func moveCategories(from source: IndexSet, to destination: Int) {
        var reordered = sortedCategories
        reordered.move(fromOffsets: source, toOffset: destination)
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.reorderCategories(reordered)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "並び順を保存できませんでした")
        }
    }
}

// MARK: - Supplier Master View

// swiftlint:disable:next inclusive_language
public struct SupplierMasterView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query private var allSuppliers: [SupplierEntity]

    @State private var isShowingAddAlert: Bool = false
    @State private var newSupplierName: String = ""
    @State private var renamingSupplier: SupplierEntity?
    @State private var renameText: String = ""
    @State private var pendingDeleteSupplier: SupplierEntity?
    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        Group {
            if sortedSuppliers.isEmpty {
                EmptyStateView(
                    title: "仕入先がありません",
                    message: "「スーパー」「八百屋」「業務用食材店」などを登録すると、買い物リストが仕入先別に整理されます。",
                    systemImage: "storefront",
                    actionTitle: "仕入先を追加",
                    actionSystemImage: "plus"
                ) {
                    newSupplierName = ""
                    isShowingAddAlert = true
                }
            } else {
                List {
                    Section {
                        ForEach(sortedSuppliers, id: \.id) { supplier in
                            Button {
                                renamingSupplier = supplier
                                renameText = supplier.name
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(supplier.name)
                                            .font(.body)
                                            .foregroundStyle(.primary)
                                        Text(usageSubtitle(for: supplier))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "pencil")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .accessibilityHidden(true)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("タップして仕入先名を変更")
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingDeleteSupplier = supplier
                                } label: {
                                    Label("削除", systemImage: "trash")
                                }

                                Button {
                                    renamingSupplier = supplier
                                    renameText = supplier.name
                                } label: {
                                    Label("名称変更", systemImage: "pencil")
                                }
                                .tint(.accentColor)
                            }
                        }
                        .onMove(perform: moveSuppliers)
                    } footer: {
                        Text("買い物リストのセクション順にも反映されます。項目をタップすると名称を変更できます。")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle("仕入先管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !sortedSuppliers.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    newSupplierName = ""
                    isShowingAddAlert = true
                } label: {
                    Label("仕入先を追加", systemImage: "plus")
                }
                .accessibilityIdentifier("suppliers.addButton")
            }
        }
        .alert("仕入先を追加", isPresented: $isShowingAddAlert) {
            TextField("仕入先名（例：八百屋）", text: $newSupplierName)
            Button("キャンセル", role: .cancel) {
                newSupplierName = ""
            }
            Button("追加") {
                addSupplier()
            }
            .disabled(newSupplierName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("新しい仕入先名を入力してください。")
        }
        .alert(
            "仕入先名を変更",
            isPresented: Binding(
                get: { renamingSupplier != nil },
                set: { isPresented in
                    if !isPresented {
                        renamingSupplier = nil
                    }
                }
            ),
            presenting: renamingSupplier
        ) { supplier in
            TextField("仕入先名", text: $renameText)
            Button("キャンセル", role: .cancel) {
                renamingSupplier = nil
            }
            Button("保存") {
                renameSupplier(supplier)
            }
            .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { supplier in
            Text("「\(supplier.name)」の新しい名称を入力してください。")
        }
        .confirmationDialog(
            "仕入先を削除しますか？",
            isPresented: Binding(
                get: { pendingDeleteSupplier != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingDeleteSupplier = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteSupplier
        ) { supplier in
            Button("「\(supplier.name)」を削除", role: .destructive) {
                pendingDeleteSupplier = nil
                deleteSupplier(supplier)
            }
            Button("キャンセル", role: .cancel) {
                pendingDeleteSupplier = nil
            }
        } message: { supplier in
            let ingredientCount = supplier.defaultIngredients.count
            let shoppingItemCount = supplier.shoppingItems.count
            if ingredientCount > 0 || shoppingItemCount > 0 {
                Text(
                    "この仕入先を設定している食材（\(ingredientCount)件）と買い物項目（\(shoppingItemCount)件）は「未分類」に移動します。"
                )
            } else {
                Text("関連する食材や買い物項目がある場合は「未分類」に移動します。削除してよろしいですか？")
            }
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

    private func usageSubtitle(for supplier: SupplierEntity) -> String {
        let ingredientCount = supplier.defaultIngredients.count
        let shoppingCount = supplier.shoppingItems.count
        if shoppingCount > 0 {
            return "食材 \(ingredientCount)件・買い物項目 \(shoppingCount)件"
        }
        return "既定の食材 \(ingredientCount)件"
    }

    private func addSupplier() {
        let nameToCreate = newSupplierName
        newSupplierName = ""
        let repository = KitchenRepository(context: modelContext)
        do {
            _ = try repository.createSupplier(name: nameToCreate)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "仕入先を追加できませんでした")
        }
    }

    private func renameSupplier(_ supplier: SupplierEntity) {
        let updatedName = renameText
        renamingSupplier = nil
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.renameSupplier(supplier, name: updatedName)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "仕入先名を変更できませんでした")
        }
    }

    private func deleteSupplier(_ supplier: SupplierEntity) {
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.deleteSupplier(supplier)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "仕入先を削除できませんでした")
        }
    }

    private func moveSuppliers(from source: IndexSet, to destination: Int) {
        var reordered = sortedSuppliers
        reordered.move(fromOffsets: source, toOffset: destination)
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.reorderSuppliers(reordered)
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error, title: "並び順を保存できませんでした")
        }
    }
}

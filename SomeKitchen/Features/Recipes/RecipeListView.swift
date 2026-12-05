import SwiftData
import SwiftUI

public struct RecipeListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var searchText = ""
    @State private var selectedCategoryID: UUID?
    @State private var includeArchived = false
    @State private var sortOrder: RecipeSortOrder = .updatedAtDescending

    @State private var recipes: [RecipeEntity] = []
    @State private var categories: [CategoryEntity] = []
    @State private var photoPathsByID: [UUID: String] = [:]

    @State private var isPresentingCreateSheet = false
    @State private var presentedError: PresentedError?

    public init() {}

    private var hasActiveFilter: Bool {
        selectedCategoryID != nil || includeArchived
    }

    private var selectedCategoryName: String? {
        guard let selectedCategoryID else { return nil }
        return categories.first(where: { $0.id == selectedCategoryID })?.name
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var body: some View {
        NavigationStack {
            contentView
                .navigationTitle("レシピ")
                .searchable(
                    text: $searchText,
                    prompt: "料理名・材料・カテゴリで検索"
                )
                .toolbar {
                    leadingToolbarItems
                    trailingToolbarItems
                }
                .navigationDestination(for: UUID.self) { recipeID in
                    RecipeDetailView(recipeID: recipeID)
                }
                .sheet(isPresented: $isPresentingCreateSheet) {
                    RecipeEditorView(mode: .create) { _ in
                        reloadData()
                    }
                }
                .errorAlert($presentedError)
                .onAppear {
                    reloadData()
                }
                .onChange(of: searchText) { _, _ in
                    reloadData()
                }
                .onChange(of: selectedCategoryID) { _, _ in
                    reloadData()
                }
                .onChange(of: includeArchived) { _, _ in
                    reloadData()
                }
                .onChange(of: sortOrder) { _, _ in
                    reloadData()
                }
                .onChange(of: appEnvironment.dataVersion) { _, _ in
                    reloadData()
                }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if recipes.isEmpty {
            emptyStateContent
        } else {
            recipeList
        }
    }

    private var recipeList: some View {
        List {
            if hasActiveFilter {
                filterStatusSection
            }

            Section {
                ForEach(recipes, id: \.id) { recipe in
                    NavigationLink(value: recipe.id) {
                        RecipeListRow(
                            recipe: recipe,
                            photoRelativePath: recipe.photoID.flatMap { photoPathsByID[$0] },
                            photoStore: appEnvironment.photoStore
                        )
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if recipe.isArchived {
                            Button {
                                toggleArchive(for: recipe, archive: false)
                            } label: {
                                Label("アーカイブ解除", systemImage: "arrow.uturn.backward")
                            }
                            .tint(.accentColor)
                        } else {
                            Button {
                                toggleArchive(for: recipe, archive: true)
                            } label: {
                                Label("アーカイブ", systemImage: "archivebox")
                            }
                            .tint(.orange)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var filterStatusSection: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                Text(filterSummaryText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 8)

                Button("解除") {
                    selectedCategoryID = nil
                    includeArchived = false
                }
                .font(.footnote.weight(.medium))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
        }
    }

    private var filterSummaryText: String {
        var parts: [String] = []
        if let selectedCategoryName {
            parts.append("カテゴリ: \(selectedCategoryName)")
        }
        if includeArchived {
            parts.append("アーカイブを含む")
        }
        return parts.joined(separator: "・")
    }

    @ViewBuilder
    private var emptyStateContent: some View {
        if !trimmedSearchText.isEmpty {
            ContentUnavailableView.search(text: trimmedSearchText)
        } else if selectedCategoryID != nil {
            EmptyStateView(
                title: "該当するレシピがありません",
                message: "選択中のカテゴリにレシピが登録されていません。絞り込みを解除するか、新しいレシピを追加してください。",
                systemImage: "line.3.horizontal.decrease.circle",
                showSomemaru: false,
                actionTitle: "絞り込みを解除"
            ) {
                selectedCategoryID = nil
            }
        } else {
            EmptyStateView(
                title: "レシピがまだありません",
                message: "定番料理や仕込みの分量を登録しておくと、営業日のメニュー作成や買い物リスト集計に使えます。",
                showSomemaru: true,
                actionTitle: "レシピを登録",
                actionSystemImage: "plus"
            ) {
                isPresentingCreateSheet = true
            }
        }
    }

    @ToolbarContentBuilder
    private var leadingToolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                appEnvironment.openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("設定")
            .accessibilityIdentifier("toolbar.settingsButton")
        }
    }

    @ToolbarContentBuilder
    private var trailingToolbarItems: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Section("並び順") {
                    Picker("並び順", selection: $sortOrder) {
                        ForEach(RecipeSortOrder.allCases) { order in
                            Text(order.displayName).tag(order)
                        }
                    }
                }

                Section("カテゴリで絞り込む") {
                    Picker("カテゴリ", selection: $selectedCategoryID) {
                        Text("すべてのカテゴリ").tag(UUID?.none)
                        ForEach(categories, id: \.id) { category in
                            Text(category.name).tag(UUID?.some(category.id))
                        }
                    }
                }

                Section {
                    Toggle("アーカイブを表示", isOn: $includeArchived)
                }

                if hasActiveFilter {
                    Section {
                        Button("絞り込みをリセット") {
                            selectedCategoryID = nil
                            includeArchived = false
                        }
                    }
                }
            } label: {
                Image(
                    systemName: hasActiveFilter
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle"
                )
            }
            .accessibilityLabel("並び替えと絞り込み")
            .accessibilityIdentifier("recipes.filterMenu")

            Button {
                isPresentingCreateSheet = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("レシピを追加")
            .accessibilityIdentifier("recipes.addButton")
        }
    }

    private func reloadData() {
        let repository = KitchenRepository(context: modelContext)
        do {
            let fetchedCategories = try repository.fetchCategories()
            categories = fetchedCategories

            if let selectedCategoryID,
               !fetchedCategories.contains(where: { $0.id == selectedCategoryID }) {
                self.selectedCategoryID = nil
            }

            let fetchedRecipes = try repository.fetchRecipes(
                includeArchived: includeArchived,
                searchQuery: searchText,
                categoryID: selectedCategoryID,
                sortOrder: sortOrder
            )
            recipes = fetchedRecipes

            var resolvedPaths: [UUID: String] = [:]
            for recipe in fetchedRecipes {
                guard let photoID = recipe.photoID, resolvedPaths[photoID] == nil else {
                    continue
                }
                if let asset = repository.fetchPhotoAsset(id: photoID) {
                    resolvedPaths[photoID] = asset.relativePath
                }
            }
            photoPathsByID = resolvedPaths
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func toggleArchive(for recipe: RecipeEntity, archive: Bool) {
        let repository = KitchenRepository(context: modelContext)
        do {
            if archive {
                try repository.archiveRecipe(recipe)
            } else {
                try repository.unarchiveRecipe(recipe)
            }
            appEnvironment.notifyDataDidChange()
            reloadData()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }
}

private struct RecipeListRow: View {
    let recipe: RecipeEntity
    let photoRelativePath: String?
    let photoStore: PhotoStore

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var formattedBaseYield: String {
        QuantityFormatter.formatRecipeBase(recipe.baseQuantity, unit: recipe.baseUnit)
    }

    private var hasNoIngredients: Bool {
        recipe.ingredients.isEmpty
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    if let photoRelativePath {
                        thumbnailView(relativePath: photoRelativePath)
                    }
                    titleAndMetadata(isVertical: true)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    if let photoRelativePath {
                        thumbnailView(relativePath: photoRelativePath)
                    }
                    titleAndMetadata(isVertical: false)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func thumbnailView(relativePath: String) -> some View {
        StoredPhotoView(
            relativePath: relativePath,
            photoStore: photoStore,
            useThumbnail: true,
            maxThumbnailDimension: 224,
            contentMode: .fill
        )
        .frame(width: 56, height: 56)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func titleAndMetadata(isVertical: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(recipe.name)
                .font(.headline)
                .foregroundStyle(recipe.isArchived ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)

            if isVertical {
                VStack(alignment: .leading, spacing: 4) {
                    primaryMetadataItems
                    statusBadges
                }
            } else {
                HStack(spacing: 8) {
                    primaryMetadataItems
                }
                if hasNoIngredients || recipe.isArchived {
                    HStack(spacing: 6) {
                        statusBadges
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var primaryMetadataItems: some View {
        if let categoryName = recipe.category?.name {
            Text(categoryName)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.14))
                )
        }

        Text("基本量 \(formattedBaseYield)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var statusBadges: some View {
        if hasNoIngredients {
            Text("材料未登録")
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

        if recipe.isArchived {
            Text("アーカイブ")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color.orange.opacity(0.16))
                )
        }
    }
}

import SwiftData
import SwiftUI

public struct RecipeDetailView: View {
    private let initialRecipeID: UUID

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var currentRecipeID: UUID
    @State private var recipe: RecipeEntity?
    @State private var photoRelativePath: String?
    @State private var editorMode: RecipeEditorMode?
    @State private var isConfirmingDelete = false
    @State private var duplicatedRecipeInfo: DuplicatedRecipeInfo?
    @State private var presentedError: PresentedError?

    public init(recipeID: UUID) {
        self.initialRecipeID = recipeID
        self._currentRecipeID = State(initialValue: recipeID)
    }

    public var body: some View {
        Group {
            if let recipe {
                recipeContent(recipe)
            } else {
                ContentUnavailableView(
                    "レシピが見つかりません",
                    systemImage: "book.closed",
                    description: Text("このレシピは削除された可能性があります。")
                )
            }
        }
        .navigationTitle(recipe?.name ?? "レシピ詳細")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            detailToolbarItems
        }
        .sheet(item: $editorMode) { mode in
            RecipeEditorView(mode: mode) { savedID in
                currentRecipeID = savedID
                loadRecipe()
            }
        }
        .confirmationDialog(
            "このレシピを完全に削除しますか？",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            if let recipe, !recipe.isArchived {
                Button("代わりにアーカイブ") {
                    toggleArchive(for: recipe, archive: true)
                }
            }
            Button("完全に削除", role: .destructive) {
                deleteRecipePermanently()
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            if let recipe {
                Text("「\(recipe.name)」の材料・手順・メモが完全に削除され、元に戻せません。今後使わないだけであれば「アーカイブ」をおすすめします。")
            }
        }
        .alert(
            "レシピを複製しました",
            isPresented: Binding(
                get: { duplicatedRecipeInfo != nil },
                set: { isPresented in
                    if !isPresented {
                        duplicatedRecipeInfo = nil
                    }
                }
            ),
            presenting: duplicatedRecipeInfo
        ) { info in
            Button("コピーを開く") {
                currentRecipeID = info.id
                duplicatedRecipeInfo = nil
                loadRecipe()
            }
            Button("閉じる", role: .cancel) {
                duplicatedRecipeInfo = nil
            }
        } message: { info in
            Text("「\(info.name)」を作成しました。")
        }
        .errorAlert($presentedError)
        .onAppear {
            loadRecipe()
        }
        .onChange(of: appEnvironment.dataVersion) { _, _ in
            loadRecipe()
        }
        .onChange(of: initialRecipeID) { _, newValue in
            currentRecipeID = newValue
            loadRecipe()
        }
    }

    private func recipeContent(_ recipe: RecipeEntity) -> some View {
        List {
            if let photoRelativePath {
                Section {
                    coverPhotoView(relativePath: photoRelativePath, recipeName: recipe.name)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            overviewSection(recipe)
            ingredientsSection(recipe)
            stepsSection(recipe)

            if !recipe.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                notesSection(recipe.notes)
            }
        }
        .listStyle(.insetGrouped)
    }

    private func coverPhotoView(relativePath: String, recipeName: String) -> some View {
        Color.clear
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 280)
            .overlay {
                StoredPhotoView(
                    relativePath: relativePath,
                    photoStore: appEnvironment.photoStore,
                    useThumbnail: false,
                    contentMode: .fill,
                    accessibilityLabel: "\(recipeName)の完成写真"
                )
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func overviewSection(_ recipe: RecipeEntity) -> some View {
        Section("基本情報") {
            if recipe.isArchived {
                HStack(spacing: 8) {
                    Image(systemName: "archivebox")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("このレシピはアーカイブされています")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }

            LabeledContent("基本量") {
                Text(QuantityFormatter.formatRecipeBase(recipe.baseQuantity, unit: recipe.baseUnit))
                    .font(.headline)
                    .foregroundStyle(.primary)
            }

            LabeledContent("カテゴリ") {
                Text(recipe.category?.name ?? "未分類")
                    .foregroundStyle(recipe.category == nil ? .secondary : .primary)
            }
        }
    }

    private func ingredientsSection(_ recipe: RecipeEntity) -> some View {
        let sorted = recipe.sortedIngredients
        return Section {
            if sorted.isEmpty {
                Text("材料はまだ登録されていません。「編集」から追加できます。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(sorted, id: \.id) { row in
                    RecipeIngredientDetailRow(row: row)
                }
            }
        } header: {
            Text("材料（基本量 \(QuantityFormatter.formatRecipeBase(recipe.baseQuantity, unit: recipe.baseUnit)) あたり）")
        }
    }

    private func stepsSection(_ recipe: RecipeEntity) -> some View {
        let sorted = recipe.sortedSteps
        return Section("調理手順") {
            if sorted.isEmpty {
                Text("調理手順はまだ登録されていません。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { index, step in
                    RecipeStepDetailRow(stepNumber: index + 1, text: step.text)
                }
            }
        }
    }

    private func notesSection(_ notes: String) -> some View {
        Section("メモ") {
            Text(notes)
                .font(.body)
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .padding(.vertical, 2)
        }
    }

    @ToolbarContentBuilder
    private var detailToolbarItems: some ToolbarContent {
        if let recipe {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("編集") {
                    editorMode = .edit(recipe.id)
                }
                .accessibilityIdentifier("recipeDetail.editButton")

                Menu {
                    Button {
                        duplicateRecipe(recipe)
                    } label: {
                        Label("複製", systemImage: "plus.square.on.square")
                    }

                    Button {
                        toggleArchive(for: recipe, archive: !recipe.isArchived)
                    } label: {
                        Label(
                            recipe.isArchived ? "アーカイブ解除" : "アーカイブ",
                            systemImage: recipe.isArchived ? "arrow.uturn.backward" : "archivebox"
                        )
                    }

                    Divider()

                    Button(role: .destructive) {
                        isConfirmingDelete = true
                    } label: {
                        Label("完全に削除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("その他の操作")
                .accessibilityIdentifier("recipeDetail.moreMenu")
            }
        }
    }

    private func loadRecipe() {
        let repository = KitchenRepository(context: modelContext)
        do {
            let fetched = try repository.fetchRecipe(id: currentRecipeID)
            recipe = fetched
            if let photoID = fetched?.photoID,
               let asset = repository.fetchPhotoAsset(id: photoID) {
                photoRelativePath = asset.relativePath
            } else {
                photoRelativePath = nil
            }
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func duplicateRecipe(_ source: RecipeEntity) {
        let repository = KitchenRepository(context: modelContext)
        do {
            let copy = try repository.duplicateRecipe(source)
            appEnvironment.notifyDataDidChange()
            duplicatedRecipeInfo = DuplicatedRecipeInfo(id: copy.id, name: copy.name)
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func toggleArchive(for target: RecipeEntity, archive: Bool) {
        let repository = KitchenRepository(context: modelContext)
        do {
            if archive {
                try repository.archiveRecipe(target)
            } else {
                try repository.unarchiveRecipe(target)
            }
            appEnvironment.notifyDataDidChange()
            loadRecipe()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func deleteRecipePermanently() {
        guard let recipe else { return }
        let repository = KitchenRepository(context: modelContext)
        do {
            try repository.deleteRecipePermanently(recipe)
            let referencedPaths = (try? repository.referencedPhotoPaths()) ?? []
            let photoStore = appEnvironment.photoStore
            Task {
                _ = try? await photoStore.garbageCollect(referencedPaths: referencedPaths)
            }
            appEnvironment.notifyDataDidChange()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }
}

private struct DuplicatedRecipeInfo: Identifiable {
    let id: UUID
    let name: String
}

private struct RecipeIngredientDetailRow: View {
    let row: RecipeIngredientEntity

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var ingredientName: String {
        row.ingredient?.name ?? "未設定の食材"
    }

    private var amountText: String {
        switch row.amountKind {
        case .quantified:
            if let quantity = row.quantity {
                return QuantityFormatter.formatExact(quantity, unit: row.unit)
            }
            return "未設定"
        case .qualitative:
            return (row.qualitative ?? .toTaste).displayName
        }
    }

    private var isQualitative: Bool {
        row.amountKind == .qualitative
    }

    private var trimmedNote: String {
        row.note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    nameAndBadges
                    amountView
                    if !trimmedNote.isEmpty {
                        noteView
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        nameAndBadges
                        if !trimmedNote.isEmpty {
                            noteView
                        }
                    }
                    Spacer(minLength: 8)
                    amountView
                }
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    private var nameAndBadges: some View {
        HStack(spacing: 6) {
            Text(ingredientName)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)

            if row.isOptional {
                Text("任意")
                    .font(.caption.weight(.medium))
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
    }

    @ViewBuilder
    private var amountView: some View {
        if isQualitative {
            Text(amountText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(Color.accentColor.opacity(0.14))
                )
        } else {
            Text(amountText)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var noteView: some View {
        Text(trimmedNote)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}

private struct RecipeStepDetailRow: View {
    let stepNumber: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(stepNumber)")
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.accentColor)
                .frame(minWidth: 26, minHeight: 26)
                .background(
                    Circle()
                        .fill(Color.accentColor.opacity(0.14))
                )
                .accessibilityHidden(true)

            Text(text)
                .font(.body)
                .lineSpacing(4)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("手順\(stepNumber)、\(text)")
    }
}

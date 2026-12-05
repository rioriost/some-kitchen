import PhotosUI
import SwiftData
import SwiftUI
import UIKit

public enum RecipeEditorMode: Identifiable, Hashable, Sendable {
    case create
    case edit(UUID)

    public var id: String {
        switch self {
        case .create:
            return "create"
        case .edit(let recipeID):
            return "edit-\(recipeID.uuidString)"
        }
    }
}

public struct RecipeEditorView: View {
    private let mode: RecipeEditorMode
    private let onSaved: ((UUID) -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var draft = RecipeDraft()
    @State private var baseQuantityInput: Decimal? = 1
    @State private var categories: [CategoryEntity] = []
    @State private var ingredientsByID: [UUID: IngredientEntity] = [:]
    @State private var currentPhotoRelativePath: String?
    @State private var sessionCreatedPhotoIDs: Set<UUID> = []

    @State private var hasLoaded = false
    @State private var isSaving = false
    @State private var isProcessingPhoto = false

    @State private var isAddingCategory = false
    @State private var newCategoryName = ""

    @State private var isPresentingIngredientPicker = false
    @State private var isPresentingPhotoPicker = false
    @State private var isPresentingCamera = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var cameraFallbackReason: CameraFallbackReason?
    @State private var presentedError: PresentedError?

    public init(
        mode: RecipeEditorMode,
        onSaved: ((UUID) -> Void)? = nil
    ) {
        self.mode = mode
        self.onSaved = onSaved
    }

    private var navigationTitleText: String {
        switch mode {
        case .create: return "レシピを追加"
        case .edit: return "レシピを編集"
        }
    }

    public var body: some View {
        NavigationStack {
            Form {
                basicInfoSection
                photoSection
                ingredientsSection
                stepsSection
                notesSection
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                editorToolbarItems
            }
            .photosPicker(
                isPresented: $isPresentingPhotoPicker,
                selection: $selectedPhotoItem,
                matching: .images
            )
            .fullScreenCover(isPresented: $isPresentingCamera) {
                CameraPickerView { capturedData in
                    guard let capturedData else { return }
                    Task {
                        await storeCapturedImageData(capturedData)
                    }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $isPresentingIngredientPicker) {
                IngredientQuickPickerSheet { selectedIngredient in
                    ingredientsByID[selectedIngredient.id] = selectedIngredient
                    draft.ingredients.append(
                        RecipeIngredientDraft(
                            ingredientID: selectedIngredient.id,
                            amountKind: .quantified,
                            quantity: nil,
                            unit: selectedIngredient.defaultUnit
                        )
                    )
                }
            }
            .alert("カテゴリを追加", isPresented: $isAddingCategory) {
                TextField("カテゴリ名（例：焼き物）", text: $newCategoryName)
                Button("追加") {
                    createInlineCategory()
                }
                Button("キャンセル", role: .cancel) {
                    newCategoryName = ""
                }
            } message: {
                Text("新しいレシピカテゴリ名を入力してください。")
            }
            .alert(
                cameraFallbackReason?.title ?? "",
                isPresented: Binding(
                    get: { cameraFallbackReason != nil },
                    set: { isPresented in
                        if !isPresented {
                            cameraFallbackReason = nil
                        }
                    }
                ),
                presenting: cameraFallbackReason
            ) { reason in
                Button("写真ライブラリから選ぶ") {
                    cameraFallbackReason = nil
                    isPresentingPhotoPicker = true
                }
                if reason == .permissionDenied,
                   let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    Button("設定を開く") {
                        cameraFallbackReason = nil
                        openURL(settingsURL)
                    }
                }
                Button("写真なしで続ける", role: .cancel) {
                    cameraFallbackReason = nil
                }
            } message: { reason in
                Text(reason.message)
            }
            .errorAlert($presentedError)
            .onAppear {
                loadInitialStateIfNeeded()
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    await handleSelectedPhotoItem(newItem)
                }
            }
        }
    }

    private var basicInfoSection: some View {
        Section("基本情報") {
            TextField("料理名（例：肉じゃが）", text: $draft.name)
                .accessibilityIdentifier("recipeEditor.nameField")

            Picker("カテゴリ", selection: $draft.categoryID) {
                Text("未分類").tag(UUID?.none)
                ForEach(categories, id: \.id) { category in
                    Text(category.name).tag(UUID?.some(category.id))
                }
            }

            Button {
                newCategoryName = ""
                isAddingCategory = true
            } label: {
                Label("カテゴリを追加", systemImage: "folder.badge.plus")
            }
            .frame(minHeight: 44)

            DecimalTextField(
                "基本量",
                value: $baseQuantityInput,
                placeholder: "1"
            )

            RecipeBaseUnitPicker("単位", selection: $draft.baseUnit)
        }
    }

    private var photoSection: some View {
        let photoPickerTitle = currentPhotoRelativePath == nil
            ? "写真ライブラリから選ぶ"
            : "写真を選び直す"

        return Section {
            if let currentPhotoRelativePath {
                Color.clear
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .overlay {
                        StoredPhotoView(
                            relativePath: currentPhotoRelativePath,
                            photoStore: appEnvironment.photoStore,
                            useThumbnail: false,
                            contentMode: .fill,
                            accessibilityLabel: "登録中の完成写真"
                        )
                    }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }

            if isProcessingPhoto {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("写真を保存しています…")
                        .foregroundStyle(.secondary)
                }
            }

            PhotosPicker(
                selection: $selectedPhotoItem,
                matching: .images
            ) {
                Label(photoPickerTitle, systemImage: "photo.on.rectangle")
            }
            .disabled(isProcessingPhoto)
            .frame(minHeight: 44)

            Button {
                handleCameraButtonTap()
            } label: {
                Label("カメラで撮影", systemImage: "camera")
            }
            .disabled(isProcessingPhoto)
            .frame(minHeight: 44)

            if currentPhotoRelativePath != nil {
                Button(role: .destructive) {
                    draft.photoID = nil
                    currentPhotoRelativePath = nil
                } label: {
                    Label("写真を削除", systemImage: "trash")
                }
                .disabled(isProcessingPhoto)
                .frame(minHeight: 44)
            }
        } header: {
            Text("完成写真")
        } footer: {
            Text("写真は任意です。登録しなくてもレシピを保存できます。")
        }
    }

    private var ingredientsSection: some View {
        Section {
            ForEach($draft.ingredients) { $ingredientRow in
                RecipeIngredientEditorRow(
                    row: $ingredientRow,
                    ingredient: ingredientsByID[ingredientRow.ingredientID]
                )
            }
            .onDelete { offsets in
                draft.ingredients.remove(atOffsets: offsets)
            }

            Button {
                isPresentingIngredientPicker = true
            } label: {
                Label("材料を追加", systemImage: "plus.circle")
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("recipeEditor.addIngredientButton")
        } header: {
            Text("材料")
        } footer: {
            if draft.ingredients.isEmpty {
                Text("材料は0件のまま下書き保存し、あとから追加できます。")
            }
        }
    }

    private var stepsSection: some View {
        Section("調理手順") {
            ForEach(Array(draft.steps.enumerated()), id: \.element.id) { index, step in
                VStack(alignment: .leading, spacing: 4) {
                    Text("手順 \(index + 1)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "調理手順を入力",
                        text: stepTextBinding(for: step.id),
                        axis: .vertical
                    )
                    .lineLimit(2...6)
                }
                .padding(.vertical, 2)
            }
            .onDelete { offsets in
                draft.steps.remove(atOffsets: offsets)
            }

            Button {
                draft.steps.append(RecipeStepDraft(text: ""))
            } label: {
                Label("手順を追加", systemImage: "plus.circle")
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("recipeEditor.addStepButton")
        }
    }

    private var notesSection: some View {
        Section("メモ") {
            TextField(
                "コツや仕込みメモ",
                text: $draft.notes,
                axis: .vertical
            )
            .lineLimit(3...8)
            .accessibilityIdentifier("recipeEditor.notesField")
        }
    }

    @ToolbarContentBuilder
    private var editorToolbarItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("キャンセル") {
                handleCancel()
            }
            .accessibilityIdentifier("recipeEditor.cancelButton")
        }

        ToolbarItem(placement: .confirmationAction) {
            Button("保存") {
                saveRecipe()
            }
            .disabled(isSaving || isProcessingPhoto)
            .accessibilityIdentifier("recipeEditor.saveButton")
        }

        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("完了") {
                dismissKeyboard()
            }
        }
    }
}

private extension RecipeEditorView {
    func stepTextBinding(for stepID: UUID) -> Binding<String> {
        Binding(
            get: {
                draft.steps.first(where: { $0.id == stepID })?.text ?? ""
            },
            set: { newValue in
                guard let index = draft.steps.firstIndex(where: { $0.id == stepID }) else {
                    return
                }
                draft.steps[index].text = newValue
            }
        )
    }

    func loadInitialStateIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true

        let repository = KitchenRepository(context: modelContext)
        do {
            categories = try repository.fetchCategories()
            let allIngredients = try repository.fetchIngredients()
            ingredientsByID = Dictionary(uniqueKeysWithValues: allIngredients.map { ($0.id, $0) })

            switch mode {
            case .create:
                draft = RecipeDraft()
                baseQuantityInput = draft.baseQuantity
                currentPhotoRelativePath = nil

            case .edit(let recipeID):
                guard let recipe = try repository.fetchRecipe(id: recipeID) else {
                    presentedError = PresentedError(error: RepositoryError.entityNotFound)
                    return
                }
                draft = RecipeDraft.from(recipe)
                baseQuantityInput = recipe.baseQuantity
                if let photoID = recipe.photoID,
                   let asset = repository.fetchPhotoAsset(id: photoID) {
                    currentPhotoRelativePath = asset.relativePath
                } else {
                    currentPhotoRelativePath = nil
                }
            }
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    func createInlineCategory() {
        let repository = KitchenRepository(context: modelContext)
        do {
            let created = try repository.createCategory(name: newCategoryName)
            newCategoryName = ""
            categories = try repository.fetchCategories()
            draft.categoryID = created.id
            appEnvironment.notifyDataDidChange()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    func handleCameraButtonTap() {
        switch CameraPermissionHelper.availability() {
        case .unavailable:
            cameraFallbackReason = .unavailable
        case .permissionDenied:
            cameraFallbackReason = .permissionDenied
        case .available:
            Task {
                let granted = await CameraPermissionHelper.requestAccessIfNeeded()
                if granted {
                    isPresentingCamera = true
                } else {
                    cameraFallbackReason = .permissionDenied
                }
            }
        }
    }

    func handleSelectedPhotoItem(_ item: PhotosPickerItem) async {
        selectedPhotoItem = nil
        isProcessingPhoto = true
        defer { isProcessingPhoto = false }

        do {
            guard let rawData = try await item.loadTransferable(type: Data.self),
                  !rawData.isEmpty else {
                presentedError = PresentedError(
                    title: "写真を読み込めませんでした",
                    message: "選択された画像を読み込めませんでした。",
                    recoverySuggestion: "別の写真を選ぶか、写真なしでレシピの登録を続けてください。"
                )
                return
            }
            await persistPhotoData(rawData)
        } catch {
            presentedError = PresentedError(
                error: error,
                title: "写真を読み込めませんでした",
                fallbackRecovery: "別の写真を選ぶか、写真なしでレシピの登録を続けてください。"
            )
        }
    }

    func storeCapturedImageData(_ rawData: Data) async {
        isProcessingPhoto = true
        defer { isProcessingPhoto = false }
        await persistPhotoData(rawData)
    }

    func persistPhotoData(_ rawData: Data) async {
        do {
            let stored = try await appEnvironment.photoStore.saveImageData(rawData)
            let repository = KitchenRepository(context: modelContext)
            let asset = try repository.savePhotoAsset(stored)
            sessionCreatedPhotoIDs.insert(asset.id)
            draft.photoID = asset.id
            currentPhotoRelativePath = asset.relativePath
        } catch {
            presentedError = PresentedError(
                error: error,
                title: "写真を保存できませんでした",
                fallbackRecovery: "別の写真を選ぶか、写真なしでレシピの登録を続けてください。"
            )
        }
    }

    func saveRecipe() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        var finalDraft = draft
        finalDraft.baseQuantity = baseQuantityInput ?? 0

        let repository = KitchenRepository(context: modelContext)
        do {
            let saved = try repository.saveRecipe(draft: finalDraft)
            cleanupUnusedSessionPhotos(keepingPhotoID: saved.photoID, repository: repository)
            let referencedPaths = (try? repository.referencedPhotoPaths()) ?? []
            let photoStore = appEnvironment.photoStore
            Task {
                _ = try? await photoStore.garbageCollect(referencedPaths: referencedPaths)
            }
            appEnvironment.notifyDataDidChange()
            onSaved?(saved.id)
            dismiss()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    func handleCancel() {
        let repository = KitchenRepository(context: modelContext)
        cleanupUnusedSessionPhotos(keepingPhotoID: nil, repository: repository)
        let referencedPaths = (try? repository.referencedPhotoPaths()) ?? []
        let photoStore = appEnvironment.photoStore
        Task {
            _ = try? await photoStore.garbageCollect(referencedPaths: referencedPaths)
        }
        dismiss()
    }

    func cleanupUnusedSessionPhotos(
        keepingPhotoID: UUID?,
        repository: KitchenRepository
    ) {
        let candidates = sessionCreatedPhotoIDs.filter { $0 != keepingPhotoID }
        guard !candidates.isEmpty else { return }

        let allRecipes = (try? modelContext.fetch(FetchDescriptor<RecipeEntity>())) ?? []
        let referencedIDs = Set(allRecipes.compactMap(\.photoID))

        var deletedAny = false
        for photoID in candidates where !referencedIDs.contains(photoID) {
            if let asset = repository.fetchPhotoAsset(id: photoID) {
                modelContext.delete(asset)
                deletedAny = true
            }
        }
        if deletedAny {
            try? modelContext.save()
        }
    }

    func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

private enum CameraFallbackReason: Identifiable {
    case unavailable
    case permissionDenied

    var id: String {
        switch self {
        case .unavailable: return "unavailable"
        case .permissionDenied: return "permissionDenied"
        }
    }

    var title: String {
        switch self {
        case .unavailable:
            return "カメラを利用できません"
        case .permissionDenied:
            return "カメラへのアクセスが許可されていません"
        }
    }

    var message: String {
        switch self {
        case .unavailable:
            return "この端末ではカメラを利用できません。写真ライブラリから選ぶか、写真なしでレシピを保存できます。"
        case .permissionDenied:
            return "カメラで撮影するには設定アプリでカメラへのアクセスを許可してください。写真ライブラリから選ぶか、写真なしで登録を続けることもできます。"
        }
    }
}

private struct RecipeIngredientEditorRow: View {
    @Binding var row: RecipeIngredientDraft
    let ingredient: IngredientEntity?

    private var qualitativeBinding: Binding<QualitativeAmount> {
        Binding(
            get: { row.qualitative ?? .toTaste },
            set: { row.qualitative = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerView

            Picker("分量の種別", selection: $row.amountKind) {
                Text("定量").tag(AmountKind.quantified)
                Text("適量・少々").tag(AmountKind.qualitative)
            }
            .pickerStyle(.segmented)
            .onChange(of: row.amountKind) { _, newKind in
                if newKind == .qualitative && row.qualitative == nil {
                    row.qualitative = .toTaste
                }
            }

            if row.amountKind == .quantified {
                DecimalTextField(
                    "分量",
                    value: $row.quantity,
                    placeholder: "例: 200"
                )
                MeasurementUnitPicker("単位", selection: $row.unit)
            } else {
                Picker("分量表記", selection: qualitativeBinding) {
                    ForEach(QualitativeAmount.allCases) { qualitative in
                        Text(qualitative.displayName).tag(qualitative)
                    }
                }
            }

            TextField("メモ（例：一口大に切る）", text: $row.note)
                .font(.subheadline)

            Toggle("任意（お好み）", isOn: $row.isOptional)
        }
        .padding(.vertical, 6)
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ingredient?.name ?? "不明な食材")
                .font(.headline)
                .foregroundStyle(.primary)

            if let supplierName = ingredient?.defaultSupplier?.name {
                Text("仕入先: \(supplierName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

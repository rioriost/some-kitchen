import Foundation
import SwiftData
import SwiftUI

public struct MenuPlanView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query(sort: [SortDescriptor(\MenuPlanEntity.businessDateKey)])
    private var menuPlans: [MenuPlanEntity]

    @Query
    private var recipes: [RecipeEntity]

    @Query(sort: [SortDescriptor(\MenuTemplateEntity.updatedAt, order: .reverse)])
    private var templates: [MenuTemplateEntity]

    @Query
    private var shoppingLists: [ShoppingListEntity]

    @State private var isShowingRecipeSelection = false
    @State private var isShowingTemplatePicker = false
    @State private var planForSavingTemplate: MenuPlanEntity?
    @State private var editingItem: MenuPlanItemEntity?
    @State private var hasMenuChangedSinceGeneration = false
    @State private var emptyRecipeAlertNames: [String] = []
    @State private var isShowingEmptyRecipeAlert = false
    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                dateSelectorSection

                if sortedItems.isEmpty {
                    emptyStateSection
                } else {
                    dishesSection
                    primaryActionSection
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("メニュー")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        appEnvironment.openSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("設定")
                    .accessibilityIdentifier("toolbar.settingsButton")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            isShowingTemplatePicker = true
                        } label: {
                            Label("メニューセットから追加", systemImage: "square.stack")
                        }

                        Button {
                            if let plan = currentPlan {
                                planForSavingTemplate = plan
                            }
                        } label: {
                            Label("この日をセット保存", systemImage: "square.and.arrow.down")
                        }
                        .disabled(!canSaveAsTemplate)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("メニューセット")
                    .accessibilityIdentifier("menuPlan.templateMenuButton")

                    Button {
                        isShowingRecipeSelection = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("料理を追加")
                    .accessibilityIdentifier("menuPlan.addRecipeButton")
                }
            }
            .sheet(isPresented: $isShowingRecipeSelection) {
                RecipeSelectionSheet(
                    businessDate: appEnvironment.activeBusinessDate,
                    existingRecipeIDs: existingRecipeIDs
                )
            }
            .sheet(isPresented: $isShowingTemplatePicker) {
                MenuTemplateSheet(businessDate: appEnvironment.activeBusinessDate)
            }
            .sheet(item: $planForSavingTemplate) { plan in
                SaveMenuTemplateSheet(plan: plan)
            }
            .sheet(item: $editingItem) { item in
                let recipe = item.recipeID.flatMap { recipesByID[$0] }
                MenuPlanItemEditSheet(item: item, recipe: recipe)
            }
            .alert(
                "材料未登録の料理があります",
                isPresented: $isShowingEmptyRecipeAlert
            ) {
                Button("買い物リストを開く") {
                    appEnvironment.openShoppingList(for: appEnvironment.activeBusinessDate)
                }
                Button("メニューに戻る", role: .cancel) {}
            } message: {
                Text(emptyRecipeAlertMessage)
            }
            .errorAlert($presentedError)
            .onAppear {
                refreshShoppingChangeStatus()
            }
            .onChange(of: statusCheckSignature) { _, _ in
                refreshShoppingChangeStatus()
            }
        }
    }

    // MARK: - Derived State

    private var selectedDate: BusinessDate {
        appEnvironment.activeBusinessDate
    }

    private var currentPlan: MenuPlanEntity? {
        let key = selectedDate.key
        return menuPlans.first { $0.businessDateKey == key }
    }

    private var sortedItems: [MenuPlanItemEntity] {
        currentPlan?.sortedItems ?? []
    }

    private var existingRecipeIDs: Set<UUID> {
        Set(sortedItems.compactMap(\.recipeID))
    }

    private var recipesByID: [UUID: RecipeEntity] {
        Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0) })
    }

    private var canSaveAsTemplate: Bool {
        sortedItems.contains { $0.recipeID != nil }
    }

    private var activeShoppingList: ShoppingListEntity? {
        if let planList = currentPlan?.activeShoppingList {
            return planList
        }
        let key = selectedDate.key
        return shoppingLists
            .filter { $0.businessDateKey == key && $0.isActive }
            .max { lhs, rhs in
                if lhs.generatedAt != rhs.generatedAt {
                    return lhs.generatedAt < rhs.generatedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var statusCheckSignature: String {
        let planStamp = currentPlan?.updatedAt.timeIntervalSinceReferenceDate ?? 0
        let itemCount = sortedItems.count
        let listID = activeShoppingList?.id.uuidString ?? "none"
        let listFingerprint = activeShoppingList?.sourceFingerprint ?? ""
        let latestRecipeStamp = recipes.map(\.updatedAt).max()?.timeIntervalSinceReferenceDate ?? 0
        let version = appEnvironment.dataVersion
        return "\(selectedDate.key)|\(planStamp)|\(itemCount)|\(listID)|\(listFingerprint)|\(recipes.count)|\(latestRecipeStamp)|\(version)"
    }

    private var emptyRecipeAlertMessage: String {
        var seen = Set<String>()
        let uniqueNames = emptyRecipeAlertNames.filter { seen.insert($0).inserted }
        let preview = uniqueNames.prefix(5).map { "「\($0)」" }.joined(separator: "・")
        let suffix = uniqueNames.count > 5
            ? "ほか\(uniqueNames.count - 5)品"
            : ""
        return "\(preview)\(suffix)には材料が登録されていないため、買い物リストの集計には含まれません。このまま買い物リストを開きますか？"
    }

    // MARK: - Sections

    private var dateSelectorSection: some View {
        Section {
            MenuDateSelectorContent(
                selectedDate: Binding(
                    get: { appEnvironment.activeBusinessDate },
                    set: { appEnvironment.activeBusinessDate = $0 }
                )
            )
        }
    }

    private var emptyStateSection: some View {
        Section {
            VStack(spacing: 12) {
                EmptyStateView(
                    title: "この日のメニューはまだありません",
                    message: "作る料理を追加すると、必要な食材をまとめて買い物リストを作成できます。",
                    systemImage: "calendar",
                    showSomemaru: true,
                    actionTitle: "料理を追加",
                    actionSystemImage: "plus"
                ) {
                    isShowingRecipeSelection = true
                }

                if !templates.isEmpty {
                    Button {
                        isShowingTemplatePicker = true
                    } label: {
                        Label("メニューセットから追加", systemImage: "square.stack")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("menuPlan.emptyAddFromTemplateButton")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private var dishesSection: some View {
        Section("仕込みメニュー（\(sortedItems.count)品）") {
            ForEach(sortedItems) { item in
                let recipe = item.recipeID.flatMap { recipesByID[$0] }
                Button {
                    editingItem = item
                } label: {
                    MenuPlanItemRow(item: item, recipe: recipe)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        deleteMenuItem(item)
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
                }
            }
        }
    }

    private var primaryActionSection: some View {
        Section {
            Button {
                handleGenerateOrOpenShoppingList()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: activeShoppingList == nil ? "cart.badge.plus" : "cart")
                        .accessibilityHidden(true)
                    Text(activeShoppingList == nil ? "買い物リストを作成" : "買い物リストを開く")
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .accessibilityIdentifier("menuPlan.generateShoppingButton")
        } footer: {
            if activeShoppingList != nil && hasMenuChangedSinceGeneration {
                Label(
                    "前回の作成後にメニューやレシピが変更されています。買い物リスト画面で再集計できます。",
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func deleteMenuItem(_ item: MenuPlanItemEntity) {
        do {
            let repository = KitchenRepository(context: modelContext)
            try repository.deleteMenuItem(item)
            appEnvironment.notifyDataDidChange()
            refreshShoppingChangeStatus()
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func handleGenerateOrOpenShoppingList() {
        do {
            let repository = KitchenRepository(context: modelContext)
            let plan = try currentPlan ?? repository.fetchOrCreateMenuPlan(for: selectedDate)
            let service = ShoppingListService(context: modelContext)
            let result = try service.generateOrFetchList(
                for: plan,
                defaultExcludeStaples: appEnvironment.preferences.defaultExcludeStaples
            )
            appEnvironment.notifyDataDidChange()
            refreshShoppingChangeStatus()

            if result.emptyRecipeNames.isEmpty {
                appEnvironment.openShoppingList(for: selectedDate)
            } else {
                emptyRecipeAlertNames = result.emptyRecipeNames
                isShowingEmptyRecipeAlert = true
            }
        } catch {
            presentedError = PresentedError(error: error)
        }
    }

    private func refreshShoppingChangeStatus() {
        guard let plan = currentPlan, let list = activeShoppingList else {
            hasMenuChangedSinceGeneration = false
            return
        }
        let service = ShoppingListService(context: modelContext)
        hasMenuChangedSinceGeneration = (try? service.needsRecalculation(list: list, plan: plan)) ?? false
    }
}

// MARK: - Date Selector Subview

private struct MenuDateSelectorContent: View {
    @Binding var selectedDate: BusinessDate

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private static let tokyoCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BusinessDate.storeTimeZone
        return calendar
    }()

    var body: some View {
        let today = BusinessDate.today()
        let tomorrow = today.adding(days: 1)

        VStack(alignment: .leading, spacing: 12) {
            dateNavigationHeader(today: today)
            Divider()
            quickSelectAndPicker(today: today, tomorrow: tomorrow)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func dateNavigationHeader(today: BusinessDate) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                formattedDateLabel(today: today, alignment: .leading)
                HStack(spacing: 12) {
                    previousDayButton
                    Spacer(minLength: 8)
                    nextDayButton
                }
            }
        } else {
            HStack(spacing: 8) {
                previousDayButton
                Spacer(minLength: 4)
                formattedDateLabel(today: today, alignment: .center)
                Spacer(minLength: 4)
                nextDayButton
            }
        }
    }

    private var previousDayButton: some View {
        Button {
            selectedDate = selectedDate.adding(days: -1)
        } label: {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("前の営業日")
        .accessibilityIdentifier("menuPlan.previousDayButton")
    }

    private var nextDayButton: some View {
        Button {
            selectedDate = selectedDate.adding(days: 1)
        } label: {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("次の営業日")
        .accessibilityIdentifier("menuPlan.nextDayButton")
    }

    private func formattedDateLabel(today: BusinessDate, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(selectedDate.formattedJapanese())
                .font(.headline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)

            if let relative = selectedDate.relativeLabel(today: today) {
                Text(relative)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.24 : 0.14))
                    )
                    .overlay {
                        if colorSchemeContrast == .increased {
                            Capsule()
                                .strokeBorder(Color.accentColor, lineWidth: 1)
                        }
                    }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func quickSelectAndPicker(today: BusinessDate, tomorrow: BusinessDate) -> some View {
        let dateBinding = Binding<Date>(
            get: { selectedDate.toDate() },
            set: { newDate in
                selectedDate = BusinessDate.from(date: newDate)
            }
        )

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    quickDayPill(title: "今日", target: today)
                    quickDayPill(title: "明日", target: tomorrow)
                }
                DatePicker("営業日を選択", selection: dateBinding, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .environment(\.calendar, Self.tokyoCalendar)
                    .environment(\.timeZone, BusinessDate.storeTimeZone)
                    .environment(\.locale, Locale(identifier: "ja_JP"))
                    .accessibilityIdentifier("menuPlan.datePicker")
            }
        } else {
            HStack(spacing: 8) {
                quickDayPill(title: "今日", target: today)
                quickDayPill(title: "明日", target: tomorrow)
                Spacer(minLength: 8)
                DatePicker("営業日を選択", selection: dateBinding, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.calendar, Self.tokyoCalendar)
                    .environment(\.timeZone, BusinessDate.storeTimeZone)
                    .environment(\.locale, Locale(identifier: "ja_JP"))
                    .accessibilityLabel("営業日をカレンダーから選択")
                    .accessibilityIdentifier("menuPlan.datePicker")
            }
        }
    }

    @ViewBuilder
    private func quickDayPill(title: String, target: BusinessDate) -> some View {
        let isSelected = selectedDate == target
        if isSelected {
            Button {
                selectedDate = target
            } label: {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 6)
                    .frame(minWidth: 44, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                selectedDate = target
            } label: {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 6)
                    .frame(minWidth: 44, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
    }
}

// MARK: - Dish Row Subview

private struct MenuPlanItemRow: View {
    let item: MenuPlanItemEntity
    let recipe: RecipeEntity?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    titleText
                    quantityAndBadge
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    titleText
                    Spacer(minLength: 8)
                    quantityAndBadge
                }
            }

            warningLabels
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("タップして仕込み量を変更")
    }

    private var displayName: String {
        recipe?.name ?? item.recipeNameSnapshot
    }

    private var quantityText: String {
        QuantityFormatter.formatRecipeBase(item.targetQuantity, unit: item.targetUnit)
    }

    private var multiplierBadgeText: String? {
        guard let recipe,
              let multiplier = try? recipe.baseUnit.multiplier(
                  targetQuantity: item.targetQuantity,
                  targetUnit: item.targetUnit,
                  baseQuantity: recipe.baseQuantity
              ),
              multiplier != Decimal(1) else {
            return nil
        }
        let digits = multiplier < Decimal(string: "0.01") ?? Decimal(0) ? 4 : 2
        return "×\(QuantityFormatter.formatNumber(multiplier, maxFractionDigits: digits))"
    }

    private var titleText: some View {
        Text(displayName)
            .font(.headline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var quantityAndBadge: some View {
        HStack(spacing: 6) {
            Text(quantityText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            if let badge = multiplierBadgeText {
                Text(badge)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.accentColor.opacity(colorSchemeContrast == .increased ? 0.24 : 0.14))
                    )
                    .overlay {
                        if colorSchemeContrast == .increased {
                            Capsule()
                                .strokeBorder(Color.accentColor, lineWidth: 1)
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private var warningLabels: some View {
        if let recipe {
            if recipe.isArchived {
                Label("アーカイブ済みのレシピです", systemImage: "archivebox")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if recipe.ingredients.isEmpty {
                Label("材料が未登録です（下書き）", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if !recipe.baseUnit.isCompatible(with: item.targetUnit) {
                Label(
                    "単位の再設定が必要です（基本単位: \(recipe.baseUnit.displayName)）",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        } else {
            Label("元のレシピが削除されています（集計対象外）", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

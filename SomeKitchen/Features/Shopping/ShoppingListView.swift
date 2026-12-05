import SwiftData
import SwiftUI

public struct ShoppingListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @Query private var shoppingLists: [ShoppingListEntity]
    @Query private var menuPlans: [MenuPlanEntity]
    @Query(sort: [SortDescriptor(\SupplierEntity.sortOrder), SortDescriptor(\SupplierEntity.name)])
    private var suppliers: [SupplierEntity]
    @Query private var recipes: [RecipeEntity]
    @Query private var ingredients: [IngredientEntity]

    @State private var isCompletedExpanded: Bool = false
    @State private var selectedItemForDetail: ShoppingItemEntity?
    @State private var isPresentingManualSheet: Bool = false
    @State private var presentedRecalcDiff: PresentedRecalcDiff?
    @State private var needsRecalculation: Bool = false
    @State private var emptyRecipeNoticeNames: [String] = []
    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        NavigationStack {
            contentView
                .navigationTitle("買い物")
                .toolbar {
                    leadingToolbarItems
                    trailingToolbarItems
                }
                .sheet(item: $selectedItemForDetail) { item in
                    ShoppingItemDetailSheet(
                        item: item,
                        suppliers: suppliers,
                        onSaved: { refreshRecalculationStatus() },
                        onDeleteManual: item.sourceKind == .manual ? {
                            deleteManualItem(item)
                        } : nil
                    )
                }
                .sheet(isPresented: $isPresentingManualSheet) {
                    ManualShoppingItemSheet(suppliers: suppliers) { draft in
                        try addManualItem(draft)
                    }
                }
                .sheet(item: $presentedRecalcDiff) { boxed in
                    RecalcDiffSheet(
                        businessDate: activeDate,
                        diff: boxed.diff
                    ) {
                        try applyRecalculation()
                    }
                }
                .errorAlert($presentedError)
                .task(id: recalcCheckToken) {
                    refreshRecalculationStatus()
                }
                .onChange(of: activeDate) { _, _ in
                    emptyRecipeNoticeNames = []
                }
        }
    }

    // MARK: - Derived State

    private var activeDate: BusinessDate {
        appEnvironment.activeBusinessDate
    }

    private var activeMenuPlan: MenuPlanEntity? {
        let key = activeDate.key
        return menuPlans.first { $0.businessDateKey == key }
    }

    private var activeList: ShoppingListEntity? {
        let key = activeDate.key
        return shoppingLists
            .filter { $0.businessDateKey == key && $0.isActive }
            .max { lhs, rhs in
                if lhs.generatedAt != rhs.generatedAt {
                    return lhs.generatedAt < rhs.generatedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var recalcCheckToken: String {
        let planStamp = activeMenuPlan?.updatedAt.timeIntervalSinceReferenceDate ?? 0
        let planCount = activeMenuPlan?.items.count ?? 0
        let recipeStamp = recipes.map(\.updatedAt).max()?.timeIntervalSinceReferenceDate ?? 0
        return [
            activeDate.key,
            appEnvironment.selectedTab == .shopping ? "1" : "0",
            appEnvironment.isPresentingSettings ? "1" : "0",
            "\(appEnvironment.dataVersion)",
            activeList?.id.uuidString ?? "none",
            activeList?.sourceFingerprint ?? "",
            "\(planStamp)",
            "\(planCount)",
            "\(recipes.count)",
            "\(recipeStamp)",
            "\(ingredients.count)",
            "\(suppliers.count)"
        ].joined(separator: "|")
    }

    private var shoppingService: ShoppingListService {
        ShoppingListService(context: modelContext)
    }

    // MARK: - Toolbar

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
            if let list = activeList, !list.items.isEmpty {
                ShareLink(
                    item: shareText(for: list),
                    subject: Text("買い物リスト（\(activeDate.formattedJapanese())）")
                ) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("買い物リストを共有")
                .accessibilityIdentifier("shopping.shareButton")
            }

            Button {
                isPresentingManualSheet = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("手動品目を追加")
            .accessibilityIdentifier("shopping.addManualButton")
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private var contentView: some View {
        if let list = activeList {
            activeListContent(list)
        } else {
            noListContent
        }
    }

    private func activeListContent(_ list: ShoppingListEntity) -> some View {
        let allItems = list.sortedItems
        let uncheckedItems = allItems.filter { !$0.checked && $0.sourceKind != .retainedPurchased }
        let completedItems = allItems.filter { $0.checked || $0.sourceKind == .retainedPurchased }
        let service = shoppingService

        return List {
            Section {
                ShoppingDateSwitcherBar(
                    date: activeDate,
                    onPreviousDay: { shiftDate(by: -1) },
                    onToday: { setDate(.today()) },
                    onNextDay: { shiftDate(by: 1) }
                )
                ShoppingStatusSummaryRow(
                    businessDate: activeDate,
                    uncheckedCount: uncheckedItems.count,
                    completedCount: completedItems.count
                )
            }

            if needsRecalculation, activeMenuPlan != nil {
                Section {
                    ShoppingRecalcBannerRow {
                        openRecalcDiff()
                    }
                }
            }

            if !emptyRecipeNoticeNames.isEmpty {
                Section {
                    ShoppingEmptyRecipeNoticeRow(recipeNames: emptyRecipeNoticeNames) {
                        emptyRecipeNoticeNames = []
                    }
                }
            }

            if allItems.isEmpty {
                emptyActiveListSection
            } else {
                activeListItemsSections(
                    uncheckedItems: uncheckedItems,
                    completedItems: completedItems,
                    service: service
                )
            }
        }
        .listStyle(.insetGrouped)
    }

    private var emptyActiveListSection: some View {
        Section {
            EmptyStateView(
                title: "購入予定の品目はありません",
                message: "レシピ材料が登録されていないか、品目が空になっています。手動で品目を追加するか、メニューを確認してください。",
                systemImage: "cart",
                actionTitle: "手動で品目を追加",
                actionSystemImage: "plus"
            ) {
                isPresentingManualSheet = true
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func activeListItemsSections(
        uncheckedItems: [ShoppingItemEntity],
        completedItems: [ShoppingItemEntity],
        service: ShoppingListService
    ) -> some View {
        if uncheckedItems.isEmpty {
            allCompletedBannerSection
        } else {
            let supplierGroups = groupedUncheckedSections(from: uncheckedItems)
            ForEach(supplierGroups) { group in
                Section {
                    ForEach(group.items, id: \.id) { item in
                        makeItemRow(item, service: service)
                    }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        Text("\(group.items.count)件")
                            .monospacedDigit()
                    }
                    .textCase(nil)
                }
            }
        }

        if !completedItems.isEmpty {
            completedItemsSection(completedItems, service: service)
        }
    }

    private var allCompletedBannerSection: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("すべて購入済みです")
                        .font(.headline)
                    Text("誤ってチェックした品目は下の「購入済み」から戻せます。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func completedItemsSection(
        _ completedItems: [ShoppingItemEntity],
        service: ShoppingListService
    ) -> some View {
        Section {
            Button {
                withAnimation {
                    isCompletedExpanded.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("購入済み（\(completedItems.count)件）")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: isCompletedExpanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("購入済み \(completedItems.count)件")
            .accessibilityValue(isCompletedExpanded ? "展開中" : "折りたたみ中")
            .accessibilityHint("タップで表示を切り替え")
            .accessibilityIdentifier("shopping.completedSectionToggle")

            if isCompletedExpanded {
                ForEach(completedItems, id: \.id) { item in
                    makeItemRow(item, service: service)
                }
            }
        }
    }

    private var noListContent: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ShoppingDateSwitcherBar(
                    date: activeDate,
                    onPreviousDay: { shiftDate(by: -1) },
                    onToday: { setDate(.today()) },
                    onNextDay: { shiftDate(by: 1) }
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider()
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))

            ScrollView {
                VStack(spacing: 16) {
                    if let plan = activeMenuPlan, !plan.items.isEmpty {
                        EmptyStateView(
                            title: "買い物リストを作成しましょう",
                            message: "\(activeDate.formattedJapanese()) のメニュー（\(plan.items.count)品）から、仕入先別の買い物リストを自動集計できます。",
                            systemImage: "cart.badge.plus",
                            showSomemaru: true,
                            actionTitle: "買い物リストを作成",
                            actionSystemImage: "cart.badge.plus"
                        ) {
                            createShoppingList(for: plan)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("shopping.createListEmptyState")
                    } else {
                        EmptyStateView(
                            title: "買い物リストはまだありません",
                            message: "営業日のメニューを登録すると、必要な食材を仕入先別に自動集計できます。",
                            systemImage: "cart",
                            showSomemaru: true,
                            actionTitle: "メニューを作成",
                            actionSystemImage: "calendar.badge.plus"
                        ) {
                            appEnvironment.selectedTab = .menuPlan
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        isPresentingManualSheet = true
                    } label: {
                        Label("手動で品目を追加", systemImage: "plus")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("shopping.emptyAddManualButton")
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.vertical, 32)
            }
            .background(Color(uiColor: .systemGroupedBackground))
        }
    }

    private func makeItemRow(
        _ item: ShoppingItemEntity,
        service: ShoppingListService
    ) -> ShoppingItemRow {
        let itemMetrics = service.metrics(for: item)
        let actions = ShoppingItemRowActions(
            onToggleCheck: { toggleCheck(item) },
            onOpenDetail: { selectedItemForDetail = item },
            onMarkFullOnHand: { markFullOnHand(item) },
            onDeleteManual: item.sourceKind == .manual ? { deleteManualItem(item) } : nil
        )
        return ShoppingItemRow(item: item, metrics: itemMetrics, actions: actions)
    }
}

// MARK: - Grouping & Actions

private extension ShoppingListView {
    func groupedUncheckedSections(
        from uncheckedItems: [ShoppingItemEntity]
    ) -> [SupplierSectionGroup] {
        var itemsBySupplierID: [UUID: [ShoppingItemEntity]] = [:]
        var supplierLookup: [UUID: SupplierEntity] = Dictionary(
            uniqueKeysWithValues: suppliers.map { ($0.id, $0) }
        )
        var unclassified: [ShoppingItemEntity] = []

        for item in uncheckedItems {
            if let supplier = item.supplier {
                itemsBySupplierID[supplier.id, default: []].append(item)
                if supplierLookup[supplier.id] == nil {
                    supplierLookup[supplier.id] = supplier
                }
            } else {
                unclassified.append(item)
            }
        }

        let orderedSuppliers = itemsBySupplierID.keys
            .compactMap { supplierLookup[$0] }
            .sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder {
                    return lhs.sortOrder < rhs.sortOrder
                }
                let nameOrder = lhs.name.localizedStandardCompare(rhs.name)
                if nameOrder != .orderedSame {
                    return nameOrder == .orderedAscending
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        var groups: [SupplierSectionGroup] = orderedSuppliers.compactMap { supplier in
            guard let items = itemsBySupplierID[supplier.id], !items.isEmpty else {
                return nil
            }
            return SupplierSectionGroup(
                id: supplier.id.uuidString,
                title: supplier.name,
                items: items
            )
        }

        if !unclassified.isEmpty {
            groups.append(
                SupplierSectionGroup(
                    id: "unclassified",
                    title: ShoppingShareFormatter.unclassifiedSupplierName,
                    items: unclassified
                )
            )
        }

        return groups
    }

    func shiftDate(by days: Int) {
        appEnvironment.activeBusinessDate = activeDate.adding(days: days)
    }

    func setDate(_ date: BusinessDate) {
        appEnvironment.activeBusinessDate = date
    }

    func shareText(for list: ShoppingListEntity) -> String {
        let hasUnchecked = list.items.contains { !$0.checked && $0.sourceKind != .retainedPurchased }
        return shoppingService.shareText(for: list, includeChecked: !hasUnchecked)
    }

    func createShoppingList(for plan: MenuPlanEntity) {
        do {
            let result = try shoppingService.generateOrFetchList(
                for: plan,
                defaultExcludeStaples: appEnvironment.preferences.defaultExcludeStaples
            )
            emptyRecipeNoticeNames = result.emptyRecipeNames
            refreshRecalculationStatus()
        } catch {
            presentedError = PresentedError(error: error, title: "買い物リストを作成できませんでした")
        }
    }

    func toggleCheck(_ item: ShoppingItemEntity) {
        do {
            try shoppingService.toggleCheck(item: item)
        } catch {
            presentedError = PresentedError(error: error, title: "購入状態を更新できませんでした")
        }
    }

    func markFullOnHand(_ item: ShoppingItemEntity) {
        do {
            try shoppingService.updateItemAdjustments(
                item: item,
                onHandQuantity: item.requiredQuantity,
                purchaseOverride: item.purchaseOverride,
                supplier: item.supplier,
                excludedAsStaple: item.excludedAsStaple,
                notes: item.notes
            )
        } catch {
            presentedError = PresentedError(error: error, title: "手持ち数量を更新できませんでした")
        }
    }

    func addManualItem(_ draft: ManualShoppingItemDraft) throws {
        let targetList: ShoppingListEntity
        if let existing = activeList {
            targetList = existing
        } else {
            let repository = KitchenRepository(context: modelContext)
            let plan = try repository.fetchOrCreateMenuPlan(for: activeDate)
            let generated = try shoppingService.generateOrFetchList(
                for: plan,
                defaultExcludeStaples: appEnvironment.preferences.defaultExcludeStaples
            )
            targetList = generated.list
            emptyRecipeNoticeNames = generated.emptyRecipeNames
        }

        let resolvedSupplier = draft.supplierID.flatMap { targetID in
            suppliers.first { $0.id == targetID }
        }
        _ = try shoppingService.addManualItem(
            to: targetList,
            name: draft.name,
            quantity: draft.quantity,
            unit: draft.unit,
            supplier: resolvedSupplier,
            notes: draft.notes
        )
        refreshRecalculationStatus()
    }

    func deleteManualItem(_ item: ShoppingItemEntity) {
        do {
            try shoppingService.deleteManualItem(item)
        } catch {
            presentedError = PresentedError(error: error, title: "品目を削除できませんでした")
        }
    }

    func refreshRecalculationStatus() {
        guard let list = activeList, let plan = activeMenuPlan else {
            needsRecalculation = false
            return
        }
        do {
            needsRecalculation = try shoppingService.needsRecalculation(list: list, plan: plan)
        } catch {
            needsRecalculation = false
        }
    }

    func openRecalcDiff() {
        guard let list = activeList, let plan = activeMenuPlan else {
            return
        }
        do {
            let diff = try shoppingService.previewRecalculation(list: list, plan: plan)
            presentedRecalcDiff = PresentedRecalcDiff(diff: diff)
        } catch {
            presentedError = PresentedError(error: error, title: "再集計の差分を確認できませんでした")
        }
    }

    func applyRecalculation() throws {
        guard let list = activeList, let plan = activeMenuPlan else {
            return
        }
        let emptyNames = try shoppingService.applyRecalculation(list: list, plan: plan)
        emptyRecipeNoticeNames = emptyNames
        refreshRecalculationStatus()
    }
}

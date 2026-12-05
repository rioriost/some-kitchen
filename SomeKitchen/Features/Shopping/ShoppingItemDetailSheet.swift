import SwiftData
import SwiftUI

public struct ShoppingItemDetailSheet: View {
    private let item: ShoppingItemEntity
    private let suppliers: [SupplierEntity]
    private let onSaved: () -> Void
    private let onDeleteManual: (() -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var onHandInput: Decimal?
    @State private var overrideInput: Decimal?
    @State private var selectedSupplierID: UUID?
    @State private var excludedAsStaple: Bool
    @State private var notes: String
    @State private var presentedError: PresentedError?
    @State private var isConfirmingDelete: Bool = false

    public init(
        item: ShoppingItemEntity,
        suppliers: [SupplierEntity],
        onSaved: @escaping () -> Void = {},
        onDeleteManual: (() -> Void)? = nil
    ) {
        self.item = item
        self.suppliers = suppliers
        self.onSaved = onSaved
        self.onDeleteManual = onDeleteManual
        self._onHandInput = State(initialValue: item.onHandQuantity > .zero ? item.onHandQuantity : nil)
        self._overrideInput = State(initialValue: item.purchaseOverride)
        self._selectedSupplierID = State(initialValue: item.supplier?.id)
        self._excludedAsStaple = State(initialValue: item.excludedAsStaple)
        self._notes = State(initialValue: item.notes)
    }

    public var body: some View {
        NavigationStack {
            Form {
                summarySection
                adjustmentsSection
                contributionsSection
                deleteManualSection
            }
            .navigationTitle(item.nameSnapshot)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                    .accessibilityIdentifier("shoppingDetail.cancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveAdjustments()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("shoppingDetail.saveButton")
                }
            }
            .confirmationDialog(
                "手動品目を削除しますか？",
                isPresented: $isConfirmingDelete,
                titleVisibility: .visible
            ) {
                Button("削除する", role: .destructive) {
                    onDeleteManual?()
                    dismiss()
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("「\(item.nameSnapshot)」を買い物リストから削除します。")
            }
            .errorAlert($presentedError)
        }
    }

    private var previewMetrics: ShoppingQuantityMetrics {
        ShoppingCalculator.computeMetrics(
            requiredBase: item.requiredQuantity,
            onHandBase: onHandInput ?? .zero,
            purchasedBase: item.purchasedQuantity,
            excludedAsStaple: excludedAsStaple,
            packQuantity: item.packQuantitySnapshot,
            packUnit: item.packUnitSnapshot,
            baseUnit: item.baseUnit,
            purchaseOverrideBase: overrideInput
        )
    }

    private var summarySection: some View {
        Section("数量サマリー") {
            if item.amountKind == .quantified {
                DetailMetricRow(
                    title: "必要量",
                    value: QuantityFormatter.formatBaseQuantity(
                        item.requiredQuantity,
                        baseUnit: item.baseUnit
                    )
                )
                DetailMetricRow(
                    title: "既購入量",
                    value: QuantityFormatter.formatBaseQuantity(
                        item.purchasedQuantity,
                        baseUnit: item.baseUnit
                    )
                )
                DetailMetricRow(
                    title: "不足残量",
                    value: QuantityFormatter.formatBaseQuantity(
                        previewMetrics.remainingBase,
                        baseUnit: item.baseUnit
                    )
                )
                if let packQty = item.packQuantitySnapshot,
                   let packUnit = item.packUnitSnapshot {
                    DetailMetricRow(
                        title: "パック設定",
                        value: QuantityFormatter.formatExact(packQty, unit: packUnit)
                    )
                }
                DetailMetricRow(
                    title: "最終購入予定量",
                    value: finalPlannedPurchaseText,
                    isEmphasized: true
                )
            } else {
                DetailMetricRow(
                    title: "分量表記",
                    value: item.qualitative?.displayName ?? QualitativeAmount.toTaste.displayName
                )
                DetailMetricRow(
                    title: "状態",
                    value: qualitativeStatusText,
                    isEmphasized: true
                )
            }
        }
    }

    private var adjustmentsSection: some View {
        Section("調整") {
            if item.amountKind == .quantified {
                DecimalTextField(
                    "手持ち数量",
                    value: $onHandInput,
                    placeholder: "0",
                    unitSuffix: item.baseUnit.displayName
                )
                .accessibilityIdentifier("shoppingDetail.onHandField")

                onHandQuickActionsRow

                DecimalTextField(
                    "購入数量の上書き",
                    value: $overrideInput,
                    placeholder: "自動計算",
                    unitSuffix: item.baseUnit.displayName
                )
                .accessibilityIdentifier("shoppingDetail.overrideField")

                if overrideInput != nil {
                    Button {
                        overrideInput = nil
                    } label: {
                        Label("上書き解除", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    }
                    .accessibilityIdentifier("shoppingDetail.clearOverrideButton")
                }

                if overrideInput != nil && previewMetrics.needsReview {
                    overrideWarningView
                }
            }

            Picker("仕入先", selection: $selectedSupplierID) {
                Text("未分類").tag(UUID?.none)
                ForEach(suppliers, id: \.id) { supplier in
                    Text(supplier.name).tag(Optional(supplier.id))
                }
            }
            .accessibilityIdentifier("shoppingDetail.supplierPicker")

            Toggle("常備品としてスキップ", isOn: $excludedAsStaple)
                .accessibilityIdentifier("shoppingDetail.stapleToggle")

            TextField("メモ（特売・銘柄・売り場など）", text: $notes, axis: .vertical)
                .lineLimit(2...4)
                .accessibilityIdentifier("shoppingDetail.notesField")
        }
    }

    @ViewBuilder
    private var onHandQuickActionsRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                fullOnHandButton
                clearOnHandButton
            }
            .padding(.vertical, 4)
        } else {
            HStack(spacing: 10) {
                fullOnHandButton
                clearOnHandButton
            }
            .padding(.vertical, 2)
        }
    }

    private var fullOnHandButton: some View {
        Button {
            onHandInput = item.requiredQuantity
        } label: {
            Text("全量手持ちあり")
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .disabled(item.requiredQuantity <= .zero)
        .accessibilityIdentifier("shoppingDetail.fullOnHandButton")
    }

    private var clearOnHandButton: some View {
        Button {
            onHandInput = nil
        } label: {
            Text("手持ち0")
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
        .disabled((onHandInput ?? .zero) == .zero)
        .accessibilityIdentifier("shoppingDetail.clearOnHandButton")
    }

    private var overrideWarningView: some View {
        let remainingText = QuantityFormatter.formatBaseQuantity(
            previewMetrics.remainingBase,
            baseUnit: item.baseUnit
        )
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("指定した購入数量が不足残量（\(remainingText)）を下回っています（要確認）。")
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var contributionsSection: some View {
        Section("使用料理の内訳") {
            let contributions = item.sortedContributions
            if contributions.isEmpty {
                Text(emptyContributionsMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(contributions, id: \.id) { contribution in
                    DetailMetricRow(
                        title: contribution.recipeNameSnapshot,
                        value: formattedContributionText(contribution)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var deleteManualSection: some View {
        if item.sourceKind == .manual, onDeleteManual != nil {
            Section {
                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("この手動品目を削除", systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .accessibilityIdentifier("shoppingDetail.deleteManualButton")
            }
        }
    }

    private var finalPlannedPurchaseText: String {
        if excludedAsStaple {
            return "常備品スキップ"
        }
        if previewMetrics.shortageBase == .zero {
            return "手持ち十分"
        }
        if overrideInput != nil {
            let baseText = QuantityFormatter.formatBaseQuantity(
                previewMetrics.plannedPurchaseBase,
                baseUnit: item.baseUnit
            )
            return "\(baseText)（手動指定）"
        }
        if previewMetrics.remainingBase == .zero && item.purchasedQuantity > .zero {
            return "追加購入不要"
        }
        if let packCount = previewMetrics.packCount,
           packCount > 0,
           let packQty = item.packQuantitySnapshot,
           let packUnit = item.packUnitSnapshot,
           let packTotal = previewMetrics.packPlannedPurchaseBase {
            return QuantityFormatter.formatPackPurchase(
                packCount: packCount,
                packQuantity: packQty,
                packUnit: packUnit,
                totalBaseQuantity: packTotal,
                baseUnit: item.baseUnit
            )
        }
        return QuantityFormatter.formatBaseQuantity(
            previewMetrics.plannedPurchaseBase,
            baseUnit: item.baseUnit
        )
    }

    private var qualitativeStatusText: String {
        if excludedAsStaple {
            return "常備品スキップ"
        }
        return item.checked ? "購入済み" : "購入予定"
    }

    private var emptyContributionsMessage: String {
        switch item.sourceKind {
        case .manual:
            return "手動で追加された品目です。"
        case .retainedPurchased:
            return "メニュー変更前に購入済みだった履歴です。"
        case .recipe:
            return "使用料理の内訳はありません。"
        }
    }

    private func formattedContributionText(_ contribution: ShoppingContributionEntity) -> String {
        if let qualitative = contribution.qualitative {
            return qualitative.displayName
        }
        if let origQty = contribution.originalQuantity,
           let normQty = contribution.normalizedQuantity {
            return QuantityFormatter.formatContribution(
                originalQuantity: origQty,
                originalUnit: contribution.originalUnit,
                normalizedBaseQuantity: normQty,
                baseUnit: contribution.normalizedUnit
            )
        }
        if let normQty = contribution.normalizedQuantity {
            return QuantityFormatter.formatBaseQuantity(
                normQty,
                baseUnit: contribution.normalizedUnit
            )
        }
        if let origQty = contribution.originalQuantity {
            return QuantityFormatter.formatExact(
                origQty,
                unit: contribution.originalUnit
            )
        }
        return "—"
    }

    private func saveAdjustments() {
        let resolvedSupplier = selectedSupplierID.flatMap { targetID in
            suppliers.first { $0.id == targetID }
        }
        let service = ShoppingListService(context: modelContext)
        do {
            try service.updateItemAdjustments(
                item: item,
                onHandQuantity: onHandInput ?? .zero,
                purchaseOverride: overrideInput,
                supplier: resolvedSupplier,
                excludedAsStaple: excludedAsStaple,
                notes: notes
            )
            onSaved()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error, title: "調整を保存できませんでした")
        }
    }
}

private struct DetailMetricRow: View {
    let title: String
    let value: String
    var isEmphasized: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    titleText
                    valueText
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    titleText
                    Spacer(minLength: 8)
                    valueText
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var titleText: some View {
        Text(title)
            .font(isEmphasized ? .body.weight(.semibold) : .body)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var valueText: some View {
        Text(value)
            .font(isEmphasized ? .body.weight(.semibold) : .body)
            .monospacedDigit()
            .foregroundStyle(isEmphasized ? Color.accentColor : Color.secondary)
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
            .fixedSize(horizontal: false, vertical: true)
    }
}

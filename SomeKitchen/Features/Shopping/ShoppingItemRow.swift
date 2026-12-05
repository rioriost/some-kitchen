import SwiftUI

public struct ShoppingItemRowActions {
    public let onToggleCheck: () -> Void
    public let onOpenDetail: () -> Void
    public let onMarkFullOnHand: (() -> Void)?
    public let onDeleteManual: (() -> Void)?

    public init(
        onToggleCheck: @escaping () -> Void,
        onOpenDetail: @escaping () -> Void,
        onMarkFullOnHand: (() -> Void)? = nil,
        onDeleteManual: (() -> Void)? = nil
    ) {
        self.onToggleCheck = onToggleCheck
        self.onOpenDetail = onOpenDetail
        self.onMarkFullOnHand = onMarkFullOnHand
        self.onDeleteManual = onDeleteManual
    }
}

public struct ShoppingItemRow: View {
    private let item: ShoppingItemEntity
    private let metrics: ShoppingQuantityMetrics
    private let actions: ShoppingItemRowActions

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        item: ShoppingItemEntity,
        metrics: ShoppingQuantityMetrics,
        actions: ShoppingItemRowActions
    ) {
        self.item = item
        self.metrics = metrics
        self.actions = actions
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            toggleButton
            detailButton
        }
        .padding(.vertical, 2)
        .sensoryFeedback(.selection, trigger: item.checked)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            leadingSwipeButtons
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            trailingSwipeButtons
        }
    }

    private var toggleButton: some View {
        Button(action: actions.onToggleCheck) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: item.checked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(checkIconStyle)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    headerContent
                    badgesContent
                    notesContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibilityLabel)
        .accessibilityValue(item.checked ? "購入済み" : "未購入")
        .accessibilityHint("タップで購入済みを切り替え")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("shopping.itemRow.\(item.id.uuidString)")
    }

    private var detailButton: some View {
        Button(action: actions.onOpenDetail) {
            Image(systemName: "slider.horizontal.3")
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(item.nameSnapshot)の詳細と数量調整")
        .accessibilityHint("手持ち数量や仕入先、使用料理の内訳を開きます")
        .accessibilityIdentifier("shopping.itemDetailButton.\(item.id.uuidString)")
    }

    @ViewBuilder
    private var headerContent: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                itemNameText
                quantityText
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    itemNameText
                    Spacer(minLength: 8)
                    quantityText
                }
                VStack(alignment: .leading, spacing: 4) {
                    itemNameText
                    quantityText
                }
            }
        }
    }

    private var itemNameText: some View {
        Text(item.nameSnapshot)
            .font(.headline)
            .strikethrough(item.checked, color: Color(.secondaryLabel))
            .foregroundStyle(item.checked ? Color(.secondaryLabel) : Color(.label))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var quantityText: some View {
        Text(quantityDisplayText)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(quantityForegroundStyle)
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var badgesContent: some View {
        let items = statusBadges
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(items) { badge in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: badge.systemImage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(badge.iconColor)
                            .accessibilityHidden(true)
                        Text(badge.text)
                            .font(badge.isEmphasized ? .caption.weight(.medium) : .caption)
                            .foregroundStyle(badge.textColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var notesContent: some View {
        if !item.notes.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "note.text")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(item.notes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var leadingSwipeButtons: some View {
        if item.checked {
            Button(action: actions.onToggleCheck) {
                Label("未購入", systemImage: "arrow.uturn.backward.circle")
            }
            .tint(.orange)
        } else {
            Button(action: actions.onToggleCheck) {
                Label("購入済", systemImage: "checkmark.circle.fill")
            }
            .tint(.accentColor)

            if canQuickMarkOnHand, let onMarkFullOnHand = actions.onMarkFullOnHand {
                Button(action: onMarkFullOnHand) {
                    Label("手持ちあり", systemImage: "archivebox.fill")
                }
                .tint(.teal)
            }
        }
    }

    @ViewBuilder
    private var trailingSwipeButtons: some View {
        if item.sourceKind == .manual, let onDeleteManual = actions.onDeleteManual {
            Button(role: .destructive, action: onDeleteManual) {
                Label("削除", systemImage: "trash")
            }
        }
        Button(action: actions.onOpenDetail) {
            Label("詳細", systemImage: "slider.horizontal.3")
        }
        .tint(.accentColor)
    }

    private var canQuickMarkOnHand: Bool {
        item.amountKind == .quantified
            && item.sourceKind != .retainedPurchased
            && !item.excludedAsStaple
            && metrics.shortageBase > .zero
    }

    private var checkIconStyle: Color {
        if item.checked {
            return .accentColor
        }
        return .secondary
    }

    private var quantityForegroundStyle: Color {
        if item.checked {
            return .secondary
        }
        if item.excludedAsStaple || (item.amountKind == .quantified && metrics.shortageBase == .zero) {
            return .secondary
        }
        return .accentColor
    }

    private var quantityDisplayText: String {
        if item.amountKind == .qualitative {
            if item.excludedAsStaple && !item.checked {
                return "常備品スキップ"
            }
            return item.qualitative?.displayName ?? QualitativeAmount.toTaste.displayName
        }

        if item.sourceKind == .retainedPurchased {
            return QuantityFormatter.formatBaseQuantity(
                item.purchasedQuantity,
                baseUnit: item.baseUnit
            )
        }

        if item.checked {
            if item.purchasedQuantity > .zero {
                return QuantityFormatter.formatBaseQuantity(
                    item.purchasedQuantity,
                    baseUnit: item.baseUnit
                )
            }
            if item.excludedAsStaple {
                return "常備品スキップ"
            }
            if metrics.shortageBase == .zero {
                return "手持ち十分"
            }
            return QuantityFormatter.formatBaseQuantity(
                item.requiredQuantity,
                baseUnit: item.baseUnit
            )
        }

        if item.excludedAsStaple {
            return "常備品スキップ"
        }
        if metrics.shortageBase == .zero {
            return "手持ち十分"
        }
        if item.purchaseOverride != nil {
            return QuantityFormatter.formatBaseQuantity(
                metrics.plannedPurchaseBase,
                baseUnit: item.baseUnit
            )
        }
        if metrics.remainingBase == .zero && item.purchasedQuantity > .zero {
            return "追加購入不要"
        }
        if let packCount = metrics.packCount,
           packCount > 0,
           let packQty = item.packQuantitySnapshot,
           let packUnit = item.packUnitSnapshot,
           let packTotal = metrics.packPlannedPurchaseBase {
            return QuantityFormatter.formatPackPurchase(
                packCount: packCount,
                packQuantity: packQty,
                packUnit: packUnit,
                totalBaseQuantity: packTotal,
                baseUnit: item.baseUnit
            )
        }

        return QuantityFormatter.formatBaseQuantity(
            metrics.plannedPurchaseBase,
            baseUnit: item.baseUnit
        )
    }

    private var statusBadges: [RowStatusBadge] {
        var badges: [RowStatusBadge] = []

        if item.amountKind == .quantified
            && item.purchasedQuantity > .zero
            && metrics.remainingBase > .zero {
            let purchasedText = QuantityFormatter.formatBaseQuantity(
                item.purchasedQuantity,
                baseUnit: item.baseUnit
            )
            let remainingText = QuantityFormatter.formatBaseQuantity(
                metrics.remainingBase,
                baseUnit: item.baseUnit
            )
            badges.append(
                RowStatusBadge(
                    id: "additionalShortage",
                    systemImage: "plus.circle.fill",
                    text: "購入済 \(purchasedText)・追加必要 \(remainingText)",
                    tone: .emphasis
                )
            )
        }

        if metrics.needsReview || item.needsReview {
            badges.append(
                RowStatusBadge(
                    id: "needsReview",
                    systemImage: "exclamationmark.triangle.fill",
                    text: "要確認",
                    tone: .warning
                )
            )
        }

        if item.amountKind == .quantified && item.onHandQuantity > .zero {
            let onHandText = QuantityFormatter.formatBaseQuantity(
                item.onHandQuantity,
                baseUnit: item.baseUnit
            )
            badges.append(
                RowStatusBadge(
                    id: "onHand",
                    systemImage: "house.fill",
                    text: "手持ち \(onHandText)",
                    tone: .neutral
                )
            )
        }

        if item.amountKind == .quantified && item.purchaseOverride != nil {
            badges.append(
                RowStatusBadge(
                    id: "override",
                    systemImage: "pencil.circle",
                    text: "数量指定中",
                    tone: .neutral
                )
            )
        }

        if item.sourceKind == .manual {
            badges.append(
                RowStatusBadge(
                    id: "manual",
                    systemImage: "square.and.pencil",
                    text: "手動",
                    tone: .neutral
                )
            )
        } else if item.sourceKind == .retainedPurchased {
            badges.append(
                RowStatusBadge(
                    id: "retained",
                    systemImage: "clock.arrow.circlepath",
                    text: "購入済み履歴",
                    tone: .neutral
                )
            )
        }

        return badges
    }

    private var rowAccessibilityLabel: String {
        var parts = [item.nameSnapshot, quantityDisplayText]
        parts.append(contentsOf: statusBadges.map(\.text))
        if !item.notes.isEmpty {
            parts.append("メモ \(item.notes)")
        }
        return parts.joined(separator: "、")
    }
}

private struct RowStatusBadge: Identifiable {
    enum Tone {
        case warning
        case emphasis
        case neutral
    }

    let id: String
    let systemImage: String
    let text: String
    let tone: Tone

    var isEmphasized: Bool {
        tone == .warning || tone == .emphasis
    }

    var iconColor: Color {
        switch tone {
        case .warning: return .orange
        case .emphasis: return .accentColor
        case .neutral: return .secondary
        }
    }

    var textColor: Color {
        switch tone {
        case .warning, .emphasis: return .primary
        case .neutral: return .secondary
        }
    }
}

import SwiftUI

public struct RecalcDiffSheet: View {
    private let businessDate: BusinessDate
    private let diff: RecalculationDiff
    private let onApply: () throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var presentedError: PresentedError?

    public init(
        businessDate: BusinessDate,
        diff: RecalculationDiff,
        onApply: @escaping () throws -> Void
    ) {
        self.businessDate = businessDate
        self.diff = diff
        self.onApply = onApply
    }

    public var body: some View {
        NavigationStack {
            List {
                preservationNoticeSection

                if !diff.hasChanges {
                    noQuantityChangesSection
                } else {
                    diffGroupSection(
                        title: "要確認",
                        entries: diff.needsReview
                    )
                    diffGroupSection(
                        title: "追加",
                        entries: diff.added
                    )
                    diffGroupSection(
                        title: "増加",
                        entries: diff.increased
                    )
                    diffGroupSection(
                        title: "減少",
                        entries: diff.decreased
                    )
                    diffGroupSection(
                        title: "対象外（購入済は保持）",
                        entries: diff.retainedPurchased + diff.removed
                    )
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("再集計の差分確認")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                    .accessibilityIdentifier("recalcDiff.cancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("再集計を適用") {
                        applyRecalculation()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("recalcDiff.applyButton")
                }
            }
            .errorAlert($presentedError)
        }
    }

    private var preservationNoticeSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text("手動品目と購入済み数量は保持されます")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }
                Text(preservationDetailText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
        }
    }

    private var preservationDetailText: String {
        let dateText = businessDate.formattedJapanese()
        return "\(dateText) のリストを再集計します。手動で追加した品目、購入済み数量、手持ち数量、仕入先の設定は引き継がれます。"
            + "必要量が増えて購入済み分を上回る品目は自動で未購入に戻ります。"
    }

    private var noQuantityChangesSection: some View {
        Section("変更内容") {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("必要数量の増減はありません。仕入先やパック設定・レシピ情報の更新のみ反映されます。")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func diffGroupSection(title: String, entries: [RecalculationDiffEntry]) -> some View {
        if !entries.isEmpty {
            Section("\(title)（\(entries.count)件）") {
                ForEach(entries, id: \.entryIdentifier) { entry in
                    RecalcDiffEntryRow(entry: entry)
                }
            }
        }
    }

    private func applyRecalculation() {
        do {
            try onApply()
            dismiss()
        } catch {
            presentedError = PresentedError(error: error, title: "再集計を適用できませんでした")
        }
    }
}

private extension RecalculationDiffEntry {
    var entryIdentifier: String {
        "\(changeKind.rawValue)::\(aggregationKey)"
    }
}

private struct RecalcDiffEntryRow: View {
    let entry: RecalculationDiffEntry

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerLayout
            quantityChangeLine
            additionalInfoLines
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var headerLayout: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                nameText
                changeBadge
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                nameText
                Spacer(minLength: 8)
                changeBadge
            }
        }
    }

    private var nameText: some View {
        Text(entry.name)
            .font(.headline)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var changeBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: badgeIconName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(badgeIconColor)
                .accessibilityHidden(true)
            Text(badgeTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(badgeBackgroundColor, in: Capsule())
    }

    private var quantityChangeLine: some View {
        Text(quantityTransitionText)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var additionalInfoLines: some View {
        if entry.willUncheck {
            let remainingText = QuantityFormatter.formatBaseQuantity(
                entry.additionalRemainingBase,
                baseUnit: entry.baseUnit
            )
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text("購入済みチェックを解除・追加必要 \(remainingText)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        if entry.purchasedBase > .zero && entry.changeKind != .retainedAsPurchased {
            let purchasedText = QuantityFormatter.formatBaseQuantity(
                entry.purchasedBase,
                baseUnit: entry.baseUnit
            )
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("購入済 \(purchasedText) を引き継ぎ")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var badgeTitle: String {
        switch entry.changeKind {
        case .added: return "追加"
        case .increased: return "増加"
        case .decreased: return "減少"
        case .removed: return "対象外（削除）"
        case .retainedAsPurchased: return "対象外（購入済保持）"
        case .needsReview: return "要確認"
        }
    }

    private var badgeIconName: String {
        switch entry.changeKind {
        case .added: return "plus.circle.fill"
        case .increased: return "arrow.up.circle.fill"
        case .decreased: return "arrow.down.circle.fill"
        case .removed: return "minus.circle.fill"
        case .retainedAsPurchased: return "clock.arrow.circlepath"
        case .needsReview: return "exclamationmark.triangle.fill"
        }
    }

    private var badgeIconColor: Color {
        switch entry.changeKind {
        case .added, .increased: return .accentColor
        case .decreased, .removed, .retainedAsPurchased: return .secondary
        case .needsReview: return .orange
        }
    }

    private var badgeBackgroundColor: Color {
        switch entry.changeKind {
        case .needsReview: return Color.orange.opacity(0.16)
        case .added, .increased: return Color.accentColor.opacity(0.14)
        case .decreased, .removed, .retainedAsPurchased: return Color.secondary.opacity(0.14)
        }
    }

    private var quantityTransitionText: String {
        if entry.amountKind == .qualitative {
            let label = entry.qualitative?.displayName ?? QualitativeAmount.toTaste.displayName
            switch entry.changeKind {
            case .added: return "なし → \(label)"
            case .removed: return "\(label) → 対象外"
            case .retainedAsPurchased: return "\(label) → 購入済み履歴として保持"
            default: return label
            }
        }

        let oldText = entry.previousRequiredBase.map {
            QuantityFormatter.formatBaseQuantity($0, baseUnit: entry.baseUnit)
        } ?? "なし"

        switch entry.changeKind {
        case .added:
            let newText = entry.newRequiredBase.map {
                QuantityFormatter.formatBaseQuantity($0, baseUnit: entry.baseUnit)
            } ?? "—"
            return "なし → \(newText)"

        case .removed:
            return "\(oldText) → 対象外"

        case .retainedAsPurchased:
            let purchasedText = QuantityFormatter.formatBaseQuantity(
                entry.purchasedBase,
                baseUnit: entry.baseUnit
            )
            return "\(oldText) → 対象外（購入済 \(purchasedText) を履歴保持）"

        case .increased, .decreased, .needsReview:
            let newText = entry.newRequiredBase.map {
                QuantityFormatter.formatBaseQuantity($0, baseUnit: entry.baseUnit)
            } ?? "—"
            return "\(oldText) → \(newText)"
        }
    }
}

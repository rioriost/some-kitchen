import SwiftUI

struct SupplierSectionGroup: Identifiable {
    let id: String
    let title: String
    let items: [ShoppingItemEntity]
}

struct PresentedRecalcDiff: Identifiable {
    let id = UUID()
    let diff: RecalculationDiff
}

struct ShoppingDateSwitcherBar: View {
    let date: BusinessDate
    let onPreviousDay: () -> Void
    let onToday: () -> Void
    let onNextDay: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isToday: Bool {
        date == .today()
    }

    private var relativeLabel: String? {
        date.relativeLabel(today: .today())
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    dateDisplay
                    HStack(spacing: 8) {
                        prevButton
                        Spacer(minLength: 8)
                        if !isToday {
                            todayButton
                            Spacer(minLength: 8)
                        }
                        nextButton
                    }
                }
            } else {
                HStack(spacing: 6) {
                    prevButton
                    Spacer(minLength: 4)
                    dateDisplay
                    Spacer(minLength: 4)
                    if !isToday {
                        todayButton
                    }
                    nextButton
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var dateDisplay: some View {
        HStack(spacing: 6) {
            Text(date.formattedJapanese())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if let relativeLabel {
                Text(relativeLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var prevButton: some View {
        Button(action: onPreviousDay) {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("前の営業日")
        .accessibilityIdentifier("shopping.prevDateButton")
    }

    private var todayButton: some View {
        Button("今日", action: onToday)
            .font(.subheadline.weight(.medium))
            .buttonStyle(.bordered)
            .controlSize(.small)
            .frame(minHeight: 44)
            .disabled(isToday)
            .accessibilityLabel("今日の営業日へ移動")
            .accessibilityIdentifier("shopping.todayButton")
    }

    private var nextButton: some View {
        Button(action: onNextDay) {
            Image(systemName: "chevron.right")
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("次の営業日")
        .accessibilityIdentifier("shopping.nextDateButton")
    }
}

struct ShoppingStatusSummaryRow: View {
    let businessDate: BusinessDate
    let uncheckedCount: Int
    let completedCount: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var totalCount: Int {
        uncheckedCount + completedCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    uncheckedBadge
                    completedBadge
                }
            } else {
                HStack(spacing: 16) {
                    uncheckedBadge
                    completedBadge
                    Spacer(minLength: 0)
                }
            }

            if totalCount > 0 {
                ProgressView(value: Double(completedCount), total: Double(totalCount))
                    .tint(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(businessDate.formattedJapanese())、未購入 \(uncheckedCount)件、購入済 \(completedCount)件")
    }

    private var uncheckedBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: "cart")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("未購入 \(uncheckedCount)件")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }

    private var completedBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("購入済 \(completedCount)件")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

struct ShoppingRecalcBannerRow: View {
    let onReviewRecalc: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("メニューやレシピが変更されています")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("購入済みや手動品目を保持したまま、変更内容を確認して再集計できます。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button(action: onReviewRecalc) {
                Label("差分を確認して再集計", systemImage: "arrow.triangle.2.circlepath")
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .accessibilityIdentifier("shopping.reviewRecalcButton")
        }
        .padding(.vertical, 6)
    }
}

struct ShoppingEmptyRecipeNoticeRow: View {
    let recipeNames: [String]
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("材料が未登録の料理があります")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("\(recipeNames.joined(separator: "・")) には材料が登録されていないため、集計対象外です。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("お知らせを閉じる")
        }
        .padding(.vertical, 2)
    }
}

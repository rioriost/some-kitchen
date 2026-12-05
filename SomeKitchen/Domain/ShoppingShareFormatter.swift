import Foundation

/// Lightweight value type describing one row to include in shared shopping list text (R11).
public struct ShareableShoppingItem: Sendable, Equatable {
    public let name: String
    public let supplierName: String?
    public let supplierSortOrder: Int?
    public let quantityText: String
    public let checked: Bool
    public let notes: String

    public init(
        name: String,
        supplierName: String? = nil,
        supplierSortOrder: Int? = nil,
        quantityText: String,
        checked: Bool = false,
        notes: String = ""
    ) {
        self.name = name
        self.supplierName = supplierName
        self.supplierSortOrder = supplierSortOrder
        self.quantityText = quantityText
        self.checked = checked
        self.notes = notes
    }
}

/// Formats a shopping list as plain Japanese text grouped by supplier with "未分類" last.
public enum ShoppingShareFormatter: Sendable {
    public static let unclassifiedSupplierName = "未分類"

    private struct SupplierGroup {
        let name: String
        let isUnclassified: Bool
        let sortOrder: Int
        var items: [ShareableShoppingItem]
    }

    public static func formatText(
        businessDate: BusinessDate,
        items: [ShareableShoppingItem],
        includeChecked: Bool = false
    ) -> String {
        let header = "【買い物リスト】\(businessDate.formattedJapanese())"
        let visibleItems = includeChecked ? items : items.filter { !$0.checked }

        guard !visibleItems.isEmpty else {
            return "\(header)\n購入予定の品目はありません。"
        }

        var groupsByName: [String: SupplierGroup] = [:]
        for item in visibleItems {
            let trimmedSupplier = item.supplierName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let isUnclassified = trimmedSupplier.isEmpty || trimmedSupplier == unclassifiedSupplierName
            let groupName = isUnclassified ? unclassifiedSupplierName : trimmedSupplier
            let sortOrder = isUnclassified ? Int.max : (item.supplierSortOrder ?? (Int.max - 1))

            if var existing = groupsByName[groupName] {
                existing.items.append(item)
                groupsByName[groupName] = existing
            } else {
                groupsByName[groupName] = SupplierGroup(
                    name: groupName,
                    isUnclassified: isUnclassified,
                    sortOrder: sortOrder,
                    items: [item]
                )
            }
        }

        let sortedGroups = groupsByName.values.sorted { lhs, rhs in
            if lhs.isUnclassified != rhs.isUnclassified {
                return !lhs.isUnclassified
            }
            if lhs.sortOrder != rhs.sortOrder {
                return lhs.sortOrder < rhs.sortOrder
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        var sections: [String] = [header]
        for group in sortedGroups {
            var lines: [String] = ["■ \(group.name)"]
            for item in group.items {
                lines.append(formatRow(item))
            }
            sections.append(lines.joined(separator: "\n"))
        }

        return sections.joined(separator: "\n\n")
    }

    private static func formatRow(_ item: ShareableShoppingItem) -> String {
        let checkSymbol = item.checked ? "☑" : "☐"
        let trimmedQuantity = item.quantityText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = item.notes.trimmingCharacters(in: .whitespacesAndNewlines)

        var body = "- \(checkSymbol) \(item.name)"
        if !trimmedQuantity.isEmpty {
            body += "：\(trimmedQuantity)"
        }
        if !trimmedNotes.isEmpty {
            body += "（\(trimmedNotes)）"
        }
        return body
    }
}

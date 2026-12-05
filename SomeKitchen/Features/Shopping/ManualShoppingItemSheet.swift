import SwiftUI

public struct ManualShoppingItemDraft: Sendable {
    public let name: String
    public let quantity: Decimal
    public let unit: MeasurementUnit
    public let supplierID: UUID?
    public let notes: String

    public init(
        name: String,
        quantity: Decimal,
        unit: MeasurementUnit,
        supplierID: UUID? = nil,
        notes: String = ""
    ) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.supplierID = supplierID
        self.notes = notes
    }
}

public struct ManualShoppingItemSheet: View {
    private let suppliers: [SupplierEntity]
    private let onAdd: (ManualShoppingItemDraft) throws -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var quantity: Decimal? = Decimal(1)
    @State private var unit: MeasurementUnit = .piece
    @State private var selectedSupplierID: UUID?
    @State private var notes: String = ""
    @State private var presentedError: PresentedError?

    public init(
        suppliers: [SupplierEntity],
        onAdd: @escaping (ManualShoppingItemDraft) throws -> Void
    ) {
        self.suppliers = suppliers
        self.onAdd = onAdd
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("品目") {
                    TextField("例：弁当容器、ラップ、洗剤", text: $name)
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("manualItem.nameField")

                    DecimalTextField(
                        "数量",
                        value: $quantity,
                        placeholder: "1",
                        unitSuffix: unit.displayName
                    )
                    .accessibilityIdentifier("manualItem.quantityField")

                    MeasurementUnitPicker("単位", selection: $unit)
                        .accessibilityIdentifier("manualItem.unitPicker")
                }

                Section("仕入先・メモ") {
                    Picker("仕入先", selection: $selectedSupplierID) {
                        Text("未分類").tag(UUID?.none)
                        ForEach(suppliers, id: \.id) { supplier in
                            Text(supplier.name).tag(Optional(supplier.id))
                        }
                    }
                    .accessibilityIdentifier("manualItem.supplierPicker")

                    TextField("メモ（規格・サイズなど）", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                        .accessibilityIdentifier("manualItem.notesField")
                }
            }
            .navigationTitle("手動品目を追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                    .accessibilityIdentifier("manualItem.cancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("追加") {
                        submit()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                    .accessibilityIdentifier("manualItem.saveButton")
                }
            }
            .errorAlert($presentedError)
        }
    }

    private var canSave: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let qty = quantity, !qty.isNaN else {
            return false
        }
        return qty > .zero
    }

    private func submit() {
        let draft = ManualShoppingItemDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            quantity: quantity ?? .zero,
            unit: unit,
            supplierID: selectedSupplierID,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        do {
            try onAdd(draft)
            dismiss()
        } catch {
            presentedError = PresentedError(error: error, title: "品目を追加できませんでした")
        }
    }
}

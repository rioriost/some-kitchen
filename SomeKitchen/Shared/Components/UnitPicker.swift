import SwiftUI

public struct MeasurementUnitPicker: View {
    private let title: String
    @Binding private var selection: MeasurementUnit

    public init(_ title: String = "単位", selection: Binding<MeasurementUnit>) {
        self.title = title
        self._selection = selection
    }

    public var body: some View {
        Picker(title, selection: $selection) {
            ForEach(MeasurementUnit.groupedForPicker, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.units) { unit in
                        Text(unit.displayName).tag(unit)
                    }
                }
            }
        }
    }
}

public struct RecipeBaseUnitPicker: View {
    private let title: String
    private let allowedUnits: [RecipeBaseUnit]
    @Binding private var selection: RecipeBaseUnit

    public init(
        _ title: String = "単位",
        allowedUnits: [RecipeBaseUnit] = RecipeBaseUnit.allCases,
        selection: Binding<RecipeBaseUnit>
    ) {
        self.title = title
        self.allowedUnits = allowedUnits
        self._selection = selection
    }

    public var body: some View {
        Picker(title, selection: $selection) {
            ForEach(allowedUnits) { unit in
                Text(unit.displayName).tag(unit)
            }
        }
    }
}

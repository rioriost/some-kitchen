import SwiftUI

public struct RootTabView: View {
    @Environment(AppEnvironment.self) private var appEnvironment

    public init() {}

    public var body: some View {
        @Bindable var environment = appEnvironment

        TabView(selection: $environment.selectedTab) {
            Tab("レシピ", systemImage: "book", value: AppTab.recipes) {
                RecipeListView()
            }

            Tab("メニュー", systemImage: "calendar", value: AppTab.menuPlan) {
                MenuPlanView()
            }

            Tab("買い物", systemImage: "cart", value: AppTab.shopping) {
                ShoppingListView()
            }
        }
        .sheet(isPresented: $environment.isPresentingSettings) {
            SettingsView()
        }
    }
}

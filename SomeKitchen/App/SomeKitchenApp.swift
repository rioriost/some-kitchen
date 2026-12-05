import SwiftData
import SwiftUI

@main
struct SomeKitchenApp: App {
    private let bootstrap: AppBootstrap

    init() {
        self.bootstrap = AppBootstrap.make(arguments: ProcessInfo.processInfo.arguments)
    }

    var body: some Scene {
        WindowGroup {
            switch bootstrap.state {
            case .ready(let environment):
                RootTabView()
                    .environment(environment)
                    .modelContainer(environment.container)
                    .preferredColorScheme(bootstrap.preferredColorScheme)
            case .failed(let error):
                DatabaseRecoveryView(error: error)
            }
        }
    }
}

@MainActor
private struct AppBootstrap {
    enum State {
        case ready(AppEnvironment)
        case failed(Error)
    }

    let state: State
    let preferredColorScheme: ColorScheme?

    static func make(arguments: [String]) -> AppBootstrap {
        let colorScheme = resolveColorScheme(arguments: arguments)
        do {
            let environment = try makeEnvironment(arguments: arguments)
            try applyLaunchOverrides(to: environment, arguments: arguments)
            return AppBootstrap(state: .ready(environment), preferredColorScheme: colorScheme)
        } catch {
            return AppBootstrap(state: .failed(error), preferredColorScheme: colorScheme)
        }
    }

    private static func resolveColorScheme(arguments: [String]) -> ColorScheme? {
        if arguments.contains("--force-dark") {
            return .dark
        }
        if arguments.contains("--force-light") {
            return .light
        }
        return nil
    }

    private static func makeEnvironment(arguments: [String]) throws -> AppEnvironment {
        let uiTestSuite = "jp.nishigata.somekitchen.uitests"
        if let storeIndex = arguments.firstIndex(of: "--uitesting-store-name"),
           arguments.indices.contains(storeIndex + 1) {
            let safeName = arguments[storeIndex + 1]
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "..", with: "_")
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("SomeKitchenUITests", isDirectory: true)
                .appendingPathComponent(safeName, isDirectory: true)
            return try makeIsolatedEnvironment(
                storeURL: dir.appendingPathComponent("SomeKitchen.store"),
                directory: dir,
                suiteName: uiTestSuite
            )
        }
        if let storeIndex = arguments.firstIndex(of: "--uitesting-store-path"),
           arguments.indices.contains(storeIndex + 1) {
            let storeURL = URL(fileURLWithPath: arguments[storeIndex + 1])
            return try makeIsolatedEnvironment(
                storeURL: storeURL,
                directory: storeURL.deletingLastPathComponent(),
                suiteName: uiTestSuite
            )
        }
        if arguments.contains("--uitesting") {
            let container = try ModelContainerFactory.makeInMemoryContainer()
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("SomeKitchenUITest-\(UUID().uuidString)", isDirectory: true)
            let photoStore = PhotoStore(
                baseDirectory: tempDir.appendingPathComponent("Photos", isDirectory: true),
                thumbnailDirectory: tempDir.appendingPathComponent("Thumbnails", isDirectory: true)
            )
            return AppEnvironment(
                container: container,
                photoStore: photoStore,
                preferences: BackupPreferences(suiteName: uiTestSuite)
            )
        }
        return AppEnvironment(
            container: try ModelContainerFactory.makePersistentContainer(),
            photoStore: PhotoStore(),
            preferences: BackupPreferences()
        )
    }

    private static func makeIsolatedEnvironment(
        storeURL: URL,
        directory: URL,
        suiteName: String
    ) throws -> AppEnvironment {
        let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let photoStore = PhotoStore(
            baseDirectory: directory.appendingPathComponent("Photos", isDirectory: true),
            thumbnailDirectory: directory.appendingPathComponent("Thumbnails", isDirectory: true)
        )
        return AppEnvironment(
            container: container,
            photoStore: photoStore,
            preferences: BackupPreferences(suiteName: suiteName)
        )
    }

    private static func applyLaunchOverrides(
        to environment: AppEnvironment,
        arguments: [String]
    ) throws {
        if arguments.contains("--seed-sample-data") {
            _ = try SampleDataSeeder.seedIfEmpty(
                context: environment.container.mainContext,
                referenceDate: environment.activeBusinessDate
            )
        }
        if arguments.contains("--seed-shopping-list") {
            let repo = KitchenRepository(context: environment.container.mainContext)
            if let plan = repo.fetchMenuPlan(for: environment.activeBusinessDate) {
                let service = ShoppingListService(context: environment.container.mainContext)
                _ = try service.generateOrFetchList(
                    for: plan,
                    defaultExcludeStaples: environment.preferences.defaultExcludeStaples
                )
            }
        }
        if let tabIndex = arguments.firstIndex(of: "--initial-tab"),
           arguments.indices.contains(tabIndex + 1) {
            switch arguments[tabIndex + 1] {
            case "recipes":
                environment.selectedTab = .recipes
            case "menuPlan":
                environment.selectedTab = .menuPlan
            case "shopping":
                environment.selectedTab = .shopping
            default:
                break
            }
        }
        if arguments.contains("--open-settings") {
            environment.isPresentingSettings = true
        }
    }
}

private struct DatabaseRecoveryView: View {
    let error: Error

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                SomemaruView(size: 88)
                Text("データベースを開けませんでした")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(error.localizedDescription)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let recovery = (error as? LocalizedError)?.recoverySuggestion {
                    Text(recovery)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .navigationTitle("染の台所帖")
        }
    }
}

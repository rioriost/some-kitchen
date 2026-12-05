import Foundation
import SwiftData

public enum SomeKitchenMigrationPlan: SchemaMigrationPlan {
    public static var schemas: [any VersionedSchema.Type] {
        [SomeKitchenSchemaV1.self]
    }

    public static var stages: [MigrationStage] {
        []
    }
}

public enum PersistenceError: LocalizedError, Sendable {
    case containerInitializationFailed(underlying: String)

    public var errorDescription: String? {
        switch self {
        case .containerInitializationFailed:
            return "データベースを開けませんでした。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .containerInitializationFailed(let detail):
            return "既存データを保護するため初期化は行っていません。空き容量を確認してアプリを再起動してください。（詳細: \(detail)）"
        }
    }
}

public enum ModelContainerFactory {
    public static func makePersistentContainer(storeURL: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SomeKitchenSchemaV1.self)
        let configuration: ModelConfiguration
        if let storeURL {
            let directory = storeURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            configuration = ModelConfiguration(
                "SomeKitchen",
                schema: schema,
                url: storeURL,
                cloudKitDatabase: .none
            )
        } else {
            let supportDir = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let appDir = supportDir.appendingPathComponent("SomeKitchen", isDirectory: true)
            try FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
            let defaultURL = appDir.appendingPathComponent("SomeKitchen.store")
            configuration = ModelConfiguration(
                "SomeKitchen",
                schema: schema,
                url: defaultURL,
                cloudKitDatabase: .none
            )
        }

        do {
            return try ModelContainer(
                for: schema,
                migrationPlan: SomeKitchenMigrationPlan.self,
                configurations: [configuration]
            )
        } catch {
            // Never destroy or reset the existing database on migration failure.
            throw PersistenceError.containerInitializationFailed(underlying: error.localizedDescription)
        }
    }

    public static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: SomeKitchenSchemaV1.self)
        let configuration = ModelConfiguration(
            "SomeKitchenInMemory",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: schema,
            migrationPlan: SomeKitchenMigrationPlan.self,
            configurations: [configuration]
        )
    }
}

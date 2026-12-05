import Foundation
import SwiftData
import Testing
@testable import SomeKitchen

// MARK: - Test-Local Versioned Schemas for On-Disk Migration Verification (T14)

private enum MigrationFixtureSchemaV0: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [MigratedKitchenRecord.self]
    }

    @Model
    final class MigratedKitchenRecord {
        @Attribute(.unique) var id: UUID
        var name: String
        var baseQuantity: Decimal
        var createdAt: Date

        init(
            id: UUID = UUID(),
            name: String,
            baseQuantity: Decimal,
            createdAt: Date = .now
        ) {
            self.id = id
            self.name = name
            self.baseQuantity = baseQuantity
            self.createdAt = createdAt
        }
    }
}

private enum MigrationFixtureSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        [MigratedKitchenRecord.self, MigratedKitchenTag.self]
    }

    @Model
    final class MigratedKitchenRecord {
        @Attribute(.unique) var id: UUID
        var name: String
        var baseQuantity: Decimal
        var createdAt: Date
        var notes: String = ""
        var defaultUnitRaw: String = "g"
        var isArchived: Bool = false

        init(
            id: UUID = UUID(),
            name: String,
            baseQuantity: Decimal,
            createdAt: Date = .now,
            notes: String = "",
            defaultUnitRaw: String = "g",
            isArchived: Bool = false
        ) {
            self.id = id
            self.name = name
            self.baseQuantity = baseQuantity
            self.createdAt = createdAt
            self.notes = notes
            self.defaultUnitRaw = defaultUnitRaw
            self.isArchived = isArchived
        }
    }

    @Model
    final class MigratedKitchenTag {
        @Attribute(.unique) var id: UUID
        var title: String

        init(id: UUID = UUID(), title: String) {
            self.id = id
            self.title = title
        }
    }
}

private enum MigrationFixturePlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [MigrationFixtureSchemaV0.self, MigrationFixtureSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        [
            MigrationStage.lightweight(
                fromVersion: MigrationFixtureSchemaV0.self,
                toVersion: MigrationFixtureSchemaV1.self
            )
        ]
    }
}

@Suite("Schema Migration & Store Safety (T14)")
@MainActor
struct SchemaMigrationTests {
    private func makeTemporaryDirectory(prefix: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SomeKitchen-\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func seedV0Store(at storeURL: URL, firstID: UUID, secondID: UUID) throws {
        let v0Schema = Schema(versionedSchema: MigrationFixtureSchemaV0.self)
        let v0Config = ModelConfiguration(
            "MigrationFixture",
            schema: v0Schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        let v0Container = try ModelContainer(for: v0Schema, configurations: [v0Config])
        let v0Context = v0Container.mainContext

        v0Context.insert(
            MigrationFixtureSchemaV0.MigratedKitchenRecord(id: firstID, name: "ひじき煮", baseQuantity: 1)
        )
        v0Context.insert(
            MigrationFixtureSchemaV0.MigratedKitchenRecord(id: secondID, name: "だし巻き玉子", baseQuantity: 5)
        )
        try v0Context.save()
    }

    private func openV1Container(at storeURL: URL) throws -> ModelContainer {
        let v1Schema = Schema(versionedSchema: MigrationFixtureSchemaV1.self)
        let v1Config = ModelConfiguration(
            "MigrationFixture",
            schema: v1Schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: v1Schema,
            migrationPlan: MigrationFixturePlan.self,
            configurations: [v1Config]
        )
    }

    @Test("T14: On-disk SQLite store migrates cleanly from prior VersionedSchema to newer version")
    func onDiskVersionedSchemaMigrationPreservesAllData() throws {
        let directory = try makeTemporaryDirectory(prefix: "T14-Migration")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("MigrationFixture.sqlite")

        let firstRecordID = UUID()
        let secondRecordID = UUID()

        try seedV0Store(at: storeURL, firstID: firstRecordID, secondID: secondRecordID)

        // Step 2: Reopen same on-disk store with V1 schema + SchemaMigrationPlan
        do {
            let v1Container = try openV1Container(at: storeURL)
            let v1Context = v1Container.mainContext

            let migrated = try v1Context.fetch(
                FetchDescriptor<MigrationFixtureSchemaV1.MigratedKitchenRecord>()
            )
            #expect(migrated.count == 2)

            let first = try #require(migrated.first { $0.id == firstRecordID })
            #expect(first.name == "ひじき煮")
            #expect(first.baseQuantity == 1)
            #expect(first.notes.isEmpty)
            #expect(first.defaultUnitRaw == "g")
            #expect(first.isArchived == false)

            let second = try #require(migrated.first { $0.id == secondRecordID })
            #expect(second.name == "だし巻き玉子")
            #expect(second.baseQuantity == 5)

            // Mutate new V1 fields and insert new V1 entity
            first.notes = "移行後に追記"
            first.defaultUnitRaw = "kg"
            v1Context.insert(MigrationFixtureSchemaV1.MigratedKitchenTag(title: "定番"))
            try v1Context.save()
        }

        // Step 3: Reopen migrated V1 store to confirm persisted post-migration state
        let reopenedContainer = try openV1Container(at: storeURL)
        let reopenedContext = reopenedContainer.mainContext

        let finalRecords = try reopenedContext.fetch(
            FetchDescriptor<MigrationFixtureSchemaV1.MigratedKitchenRecord>()
        )
        #expect(finalRecords.count == 2)
        let updatedFirst = try #require(finalRecords.first { $0.id == firstRecordID })
        #expect(updatedFirst.notes == "移行後に追記")
        #expect(updatedFirst.defaultUnitRaw == "kg")

        let tags = try reopenedContext.fetch(
            FetchDescriptor<MigrationFixtureSchemaV1.MigratedKitchenTag>()
        )
        #expect(tags.map(\.title) == ["定番"])
    }

    @Test("T14: ModelContainerFactory persistent store survives reopen without data loss")
    func persistentContainerReopenPreservesFullSchemaV1Graph() throws {
        let directory = try makeTemporaryDirectory(prefix: "T14-ProductionReopen")
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("SomeKitchen.store")
        let today = try #require(BusinessDate(key: "2026-09-01"))

        let seededRecipeIDs: Set<UUID>
        let generatedListID: UUID

        do {
            let container = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
            try SampleDataSeeder.seedSampleData(context: container.mainContext, referenceDate: today)
            let repo = KitchenRepository(context: container.mainContext)
            let shoppingService = ShoppingListService(context: container.mainContext)

            seededRecipeIDs = Set(try repo.fetchRecipes(includeArchived: true).map(\.id))
            let plan = try #require(repo.fetchMenuPlan(for: today))
            let (list, _) = try shoppingService.generateOrFetchList(for: plan, defaultExcludeStaples: true)
            generatedListID = list.id
        }

        let reopened = try ModelContainerFactory.makePersistentContainer(storeURL: storeURL)
        let repo = KitchenRepository(context: reopened.mainContext)

        #expect(Set(try repo.fetchRecipes(includeArchived: true).map(\.id)) == seededRecipeIDs)
        #expect(try repo.fetchCategories().count == 4)
        #expect(try repo.fetchSuppliers().count == 3)

        let persistedPlan = try #require(repo.fetchMenuPlan(for: today))
        #expect(persistedPlan.sortedItems.count == 3)
        let persistedList = try #require(persistedPlan.activeShoppingList)
        #expect(persistedList.id == generatedListID)
        #expect(persistedList.sortedItems.isEmpty == false)
    }

    @Test("T14: Corrupt store fails non-destructively without wiping existing file")
    func corruptStoreFailsWithoutDestructiveReset() throws {
        let directory = try makeTemporaryDirectory(prefix: "T14-Corrupt")
        defer { try? FileManager.default.removeItem(at: directory) }
        let corruptURL = directory.appendingPathComponent("Corrupt.store")

        let sentinelData = Data("NOT_A_VALID_SQLITE_DATABASE_SENTINEL".utf8)
        try sentinelData.write(to: corruptURL)

        var caughtPersistenceError = false
        do {
            _ = try ModelContainerFactory.makePersistentContainer(storeURL: corruptURL)
        } catch let error as PersistenceError {
            if case .containerInitializationFailed = error {
                caughtPersistenceError = true
            }
        }

        #expect(caughtPersistenceError)
        #expect(FileManager.default.fileExists(atPath: corruptURL.path))
        #expect(try Data(contentsOf: corruptURL) == sentinelData)
    }
}

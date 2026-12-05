import Foundation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import SomeKitchen

@Suite("Backup & Restore Integration Tests")
struct BackupRestoreTests {
    // MARK: - T12: Full Round-Trip

    @Test("T12: Full backup export and restore round-trip preserves all entities, Decimals, relationships, and photos across disk reopen")
    @MainActor
    func fullBackupAndRestoreRoundTripPreservesAllEntitiesAndPhotos() async throws {
        let sandboxA = try BackupTestSandbox.create(label: "T12-A")
        let sandboxB = try BackupTestSandbox.create(label: "T12-B")
        defer {
            sandboxA.cleanup()
            sandboxB.cleanup()
        }

        let ids = FullDatasetIDs()
        let (storedPhoto, expectedPhotoBytes) = try await BackupTestFixtures.populateFullDataset(
            in: sandboxA,
            ids: ids
        )

        let serviceA = AtomicBackupService(
            container: sandboxA.container,
            photoStore: sandboxA.photoStore,
            preRestoreDirectory: sandboxA.preRestoreDir,
            appVersion: "1.2.3"
        )
        let exportResult = try await serviceA.exportBackup()
        #expect(exportResult.summary.categoryCount == 2)
        #expect(exportResult.summary.supplierCount == 2)
        #expect(exportResult.summary.ingredientCount == 3)
        #expect(exportResult.summary.recipeCount == 2)
        #expect(exportResult.summary.menuPlanCount == 1)
        #expect(exportResult.summary.menuTemplateCount == 1)
        #expect(exportResult.summary.shoppingListCount == 1)
        #expect(exportResult.summary.photoCount == 1)
        #expect(exportResult.summary.totalPhotoBytes == expectedPhotoBytes.count)

        let preview = try sandboxB.service.inspectBackup(rawData: exportResult.data)
        #expect(preview.appVersion == "1.2.3")
        #expect(preview.summary.recipeCount == 2)
        #expect(preview.summary.photoCount == 1)
        // inspectBackup must not mutate store B.
        #expect(try ModelContext(sandboxB.container).fetch(FetchDescriptor<RecipeEntity>()).isEmpty)

        let restoreSummary = try await sandboxB.service.restoreBackup(rawData: exportResult.data)
        #expect(restoreSummary.recipeCount == 2)
        #expect(restoreSummary.shoppingListCount == 1)
        #expect(restoreSummary.photoCount == 1)

        // Reopen Container B from disk to verify durable persistence beyond in-memory state.
        let reopenedContainerB = try ModelContainerFactory.makePersistentContainer(
            storeURL: sandboxB.storeURL
        )
        let reopenedPhotoStoreB = PhotoStore(
            baseDirectory: sandboxB.photosDir,
            thumbnailDirectory: sandboxB.thumbsDir
        )
        try await Self.verifyStoreAndPhoto(
            container: reopenedContainerB,
            photoStore: reopenedPhotoStoreB,
            ids: ids,
            storedPhoto: storedPhoto,
            expectedPhotoBytes: expectedPhotoBytes
        )
    }

    // MARK: - T13: Corrupt & Invalid Files Leave Existing Data Untouched

    @Test("T13: Corrupted JSON and future formatVersion leave existing data untouched")
    @MainActor
    func restoreRejectsCorruptedJSONAndFutureFormatVersionWithoutMutatingExistingData() async throws {
        let sandbox = try BackupTestSandbox.create(label: "T13-JSON")
        defer { sandbox.cleanup() }

        let ids = FullDatasetIDs()
        let (storedPhoto, expectedPhotoBytes) = try await BackupTestFixtures.populateFullDataset(
            in: sandbox,
            ids: ids
        )

        let validExport = try await sandbox.service.exportBackup()
        let baseEnvelope = try BackupEnvelope.makeJSONDecoder().decode(
            BackupEnvelope.self,
            from: validExport.data
        )

        // 1. Corrupted JSON
        await #expect {
            _ = try await sandbox.service.restoreBackup(rawData: Data("{corrupted-json".utf8))
        } throws: { error in
            if case BackupValidationError.invalidJSON = error { return true }
            return false
        }

        // 2. Unsupported future formatVersion: 99
        let futureEnvelope = BackupEnvelope(
            formatVersion: 99,
            exportedAt: baseEnvelope.exportedAt,
            appVersion: baseEnvelope.appVersion,
            data: baseEnvelope.data
        )
        let futureData = try BackupEnvelope.makeJSONEncoder().encode(futureEnvelope)
        await #expect {
            _ = try await sandbox.service.restoreBackup(rawData: futureData)
        } throws: { error in
            if case BackupValidationError.unsupportedFormatVersion(found: 99, supported: _) = error {
                return true
            }
            return false
        }

        #expect(sandbox.service.listPreRestoreBackups().isEmpty)
        try await Self.verifyStoreAndPhoto(
            container: sandbox.container,
            photoStore: sandbox.photoStore,
            ids: ids,
            storedPhoto: storedPhoto,
            expectedPhotoBytes: expectedPhotoBytes
        )
    }

    @Test("T13: Missing referenced supplier, ingredient, or photo UUID leaves existing data untouched")
    @MainActor
    func restoreRejectsMissingReferencedEntitiesWithoutMutatingExistingData() async throws {
        let sandbox = try BackupTestSandbox.create(label: "T13-Refs")
        defer { sandbox.cleanup() }

        let ids = FullDatasetIDs()
        let (storedPhoto, expectedPhotoBytes) = try await BackupTestFixtures.populateFullDataset(
            in: sandbox,
            ids: ids
        )

        let validExport = try await sandbox.service.exportBackup()
        let baseEnvelope = try BackupEnvelope.makeJSONDecoder().decode(
            BackupEnvelope.self,
            from: validExport.data
        )

        let missingSupplierData = try BackupTestFixtures.encodePayload(
            BackupTestFixtures.payloadWithDanglingSupplier(
                from: baseEnvelope.data,
                supplierID: UUID()
            ),
            base: baseEnvelope
        )
        let missingIngredientData = try BackupTestFixtures.encodePayload(
            BackupTestFixtures.payloadWithDanglingRecipeIngredient(
                from: baseEnvelope.data,
                missingIngredientID: UUID()
            ),
            base: baseEnvelope
        )
        let missingPhotoData = try BackupTestFixtures.encodePayload(
            BackupTestFixtures.payloadWithDanglingPhotoRef(
                from: baseEnvelope.data,
                missingPhotoID: UUID()
            ),
            base: baseEnvelope
        )

        for candidate in [missingSupplierData, missingIngredientData, missingPhotoData] {
            await #expect {
                _ = try await sandbox.service.restoreBackup(rawData: candidate)
            } throws: { error in
                if case BackupValidationError.danglingReference = error { return true }
                return false
            }
        }

        #expect(sandbox.service.listPreRestoreBackups().isEmpty)
        try await Self.verifyStoreAndPhoto(
            container: sandbox.container,
            photoStore: sandbox.photoStore,
            ids: ids,
            storedPhoto: storedPhoto,
            expectedPhotoBytes: expectedPhotoBytes
        )
    }

    @Test("T13: Duplicate UUID, tampered photo SHA-256, non-image base64, and truncated JPEG leave existing data untouched")
    @MainActor
    func restoreRejectsDuplicateUUIDAndTamperedPhotosWithoutMutatingExistingData() async throws {
        let sandbox = try BackupTestSandbox.create(label: "T13-Photos")
        defer { sandbox.cleanup() }

        let ids = FullDatasetIDs()
        let (storedPhoto, expectedPhotoBytes) = try await BackupTestFixtures.populateFullDataset(
            in: sandbox,
            ids: ids
        )

        let validExport = try await sandbox.service.exportBackup()
        let baseEnvelope = try BackupEnvelope.makeJSONDecoder().decode(
            BackupEnvelope.self,
            from: validExport.data
        )

        // 1. Duplicate UUID
        let duplicateData = try BackupTestFixtures.encodePayload(
            Self.payloadWithDuplicateCategory(from: baseEnvelope.data),
            base: baseEnvelope
        )
        await #expect {
            _ = try await sandbox.service.restoreBackup(rawData: duplicateData)
        } throws: { error in
            if case BackupValidationError.duplicateIdentifier = error { return true }
            return false
        }

        // 2. Tampered photo SHA-256
        let tamperedChecksumData = try BackupTestFixtures.encodePayload(
            Self.payloadWithModifiedPhoto(
                from: baseEnvelope.data,
                checksumOverride: String(repeating: "0", count: 64)
            ),
            base: baseEnvelope
        )
        await #expect {
            _ = try await sandbox.service.restoreBackup(rawData: tamperedChecksumData)
        } throws: { error in
            if case BackupValidationError.photoChecksumMismatch = error { return true }
            return false
        }

        // 3. Non-image base64 payload (plain text with matching checksum)
        let nonImageData = try BackupTestFixtures.encodePayload(
            Self.payloadWithModifiedPhoto(
                from: baseEnvelope.data,
                bytesOverride: Data("This is definitely not an image file".utf8)
            ),
            base: baseEnvelope
        )
        await #expect {
            _ = try await sandbox.service.restoreBackup(rawData: nonImageData)
        } throws: { error in
            if case BackupValidationError.invalidPhotoHeader = error { return true }
            return false
        }

        // 4. Truncated JPEG header bytes: passes magic-header check, rejected by ImageIO in PhotoStore staging.
        let truncatedJPEGData = try BackupTestFixtures.encodePayload(
            Self.payloadWithModifiedPhoto(
                from: baseEnvelope.data,
                bytesOverride: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
            ),
            base: baseEnvelope
        )
        await #expect {
            _ = try await sandbox.service.restoreBackup(rawData: truncatedJPEGData)
        } throws: { error in
            if case PhotoStoreError.invalidImageData = error { return true }
            return false
        }

        #expect(sandbox.service.listPreRestoreBackups().isEmpty)
        try await Self.verifyStoreAndPhoto(
            container: sandbox.container,
            photoStore: sandbox.photoStore,
            ids: ids,
            storedPhoto: storedPhoto,
            expectedPhotoBytes: expectedPhotoBytes
        )
    }

    // MARK: - Pre-Restore Safety Backup & Overwrite Restore

    @Test("Restore writes a readable pre-restore safety backup and replaces existing store and photos")
    @MainActor
    func restoreCreatesReadablePreRestoreSafetyBackupAndReplacesExistingData() async throws {
        let sandboxA = try BackupTestSandbox.create(label: "Safety-A")
        let sandboxB = try BackupTestSandbox.create(label: "Safety-B")
        defer {
            sandboxA.cleanup()
            sandboxB.cleanup()
        }

        let idsA = FullDatasetIDs()
        let (photoA, photoABytes) = try await BackupTestFixtures.populateFullDataset(
            in: sandboxA,
            ids: idsA
        )

        // Prepare a distinct dataset B in sandbox B and export it.
        let photoBBytes = try BackupTestFixtures.makeJPEGData(width: 64, height: 64, red: 0.2, green: 0.6, blue: 0.85)
        let photoBID = UUID()
        let photoB = try await sandboxB.photoStore.saveImageData(photoBBytes, id: photoBID)
        let recipeBID = UUID()
        let contextB = ModelContext(sandboxB.container)
        let catB = CategoryEntity(id: UUID(), name: "吸い物", sortOrder: 0)
        let photoBEntity = PhotoAssetEntity(
            id: photoB.id, relativePath: photoB.relativePath, mediaType: photoB.mediaType,
            byteCount: photoB.byteCount, checksumSHA256: photoB.checksumSHA256,
            createdAt: BackupTestFixtures.fixedTimestamp
        )
        let recipeB = RecipeEntity(
            id: recipeBID, name: "お吸い物", baseQuantity: Decimal(4),
            baseUnitRaw: RecipeBaseUnit.serving.rawValue, notes: "復元先上書きテスト",
            photoID: photoBID, createdAt: BackupTestFixtures.fixedTimestamp,
            updatedAt: BackupTestFixtures.fixedTimestamp
        )
        contextB.insert(catB)
        contextB.insert(photoBEntity)
        contextB.insert(recipeB)
        recipeB.category = catB
        try contextB.save()

        let exportB = try await sandboxB.service.exportBackup()

        // Restore dataset B into sandbox A (which already holds dataset A).
        _ = try await sandboxA.service.restoreBackup(rawData: exportB.data, createPreRestoreSafetyBackup: true)

        // Verify dataset A was completely replaced by dataset B and obsolete photo A was GC'd.
        let recipesAfter = try ModelContext(sandboxA.container).fetch(FetchDescriptor<RecipeEntity>())
        #expect(recipesAfter.count == 1)
        #expect(recipesAfter.first?.id == recipeBID)
        let restoredBPhoto = try await sandboxA.photoStore.loadImageData(relativePath: photoB.relativePath)
        #expect(PhotoStore.sha256Hex(of: restoredBPhoto) == photoB.checksumSHA256)
        await #expect {
            _ = try await sandboxA.photoStore.loadImageData(relativePath: photoA.relativePath)
        } throws: { error in
            if case PhotoStoreError.fileNotFound = error { return true }
            return false
        }

        // Verify pre-restore safety backup file was generated, readable, and restores dataset A cleanly.
        let safetyBackups = sandboxA.service.listPreRestoreBackups()
        #expect(safetyBackups.count == 1)
        let safetyURL = try #require(safetyBackups.first)
        #expect(safetyURL.lastPathComponent.hasPrefix("pre-restore-"))
        #expect(safetyURL.pathExtension == BackupConstants.fileExtension)

        let safetyData = try Data(contentsOf: safetyURL)
        let safetyPreview = try sandboxA.service.inspectBackup(rawData: safetyData)
        #expect(safetyPreview.summary.recipeCount == 2)
        #expect(safetyPreview.summary.photoCount == 1)

        _ = try await sandboxA.service.restoreBackup(rawData: safetyData, createPreRestoreSafetyBackup: false)
        try await Self.verifyStoreAndPhoto(
            container: sandboxA.container,
            photoStore: sandboxA.photoStore,
            ids: idsA,
            storedPhoto: photoA,
            expectedPhotoBytes: photoABytes
        )
    }

    // MARK: - BackupDocument & BackupPreferences

    @Test("BackupDocument and BackupPreferences store metadata and format filenames")
    func backupDocumentAndPreferencesRoundTrip() throws {
        #expect(UTType.someKitchenBackup.identifier == BackupConstants.utTypeIdentifier)
        #expect(UTType.someKitchenBackup.conforms(to: .json))
        #expect(BackupDocument.readableContentTypes == [.someKitchenBackup, .json])
        #expect(BackupDocument.writableContentTypes == [.someKitchenBackup])

        let payload = Data(#"{"hello":"world"}"#.utf8)
        let document = BackupDocument(data: payload)
        #expect(document.data == payload)

        let suiteName = "com.somekitchen.tests.backup-prefs.\(UUID().uuidString)"
        let prefs = BackupPreferences(suiteName: suiteName)
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }

        #expect(prefs.lastBackupDate == nil)
        #expect(prefs.defaultExcludeStaples == false)

        let savedDate = Date(timeIntervalSince1970: 1_765_000_000)
        prefs.lastBackupDate = savedDate
        prefs.defaultExcludeStaples = true
        #expect(prefs.lastBackupDate == savedDate)
        #expect(prefs.defaultExcludeStaples == true)

        prefs.lastBackupDate = nil
        #expect(prefs.lastBackupDate == nil)

        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone(identifier: "Asia/Tokyo")
        comps.year = 2026
        comps.month = 12
        comps.day = 5
        comps.hour = 12
        comps.minute = 34
        comps.second = 56
        let sampleDate = try #require(comps.date)
        #expect(
            BackupPreferences.suggestedFilename(date: sampleDate)
                == "some-kitchen-backup-20261205-123456.somekitchenbackup"
        )
    }
}

// MARK: - Test Helpers

private extension BackupRestoreTests {
    @MainActor
    static func verifyStoreAndPhoto(
        container: ModelContainer,
        photoStore: PhotoStore,
        ids: FullDatasetIDs,
        storedPhoto: StoredPhotoInfo,
        expectedPhotoBytes: Data
    ) async throws {
        let context = ModelContext(container)
        try BackupTestFixtures.verifyFullDataset(in: context, ids: ids, storedPhoto: storedPhoto)

        let actualBytes = try await photoStore.loadImageData(relativePath: storedPhoto.relativePath)
        #expect(actualBytes == expectedPhotoBytes)
        #expect(PhotoStore.sha256Hex(of: actualBytes) == storedPhoto.checksumSHA256)
    }

    static func payloadWithDuplicateCategory(from payload: BackupPayload) -> BackupPayload {
        var categories = payload.categories
        if let first = categories.first {
            categories.append(CategoryDTO(id: first.id, name: "重複カテゴリ", sortOrder: 99))
        }
        return BackupPayload(
            categories: categories, suppliers: payload.suppliers, ingredients: payload.ingredients,
            recipes: payload.recipes, menuPlans: payload.menuPlans, menuTemplates: payload.menuTemplates,
            shoppingLists: payload.shoppingLists, photos: payload.photos
        )
    }

    static func payloadWithModifiedPhoto(
        from payload: BackupPayload,
        bytesOverride: Data? = nil,
        checksumOverride: String? = nil
    ) -> BackupPayload {
        var photos = payload.photos
        if let first = photos.first {
            let newBase64 = bytesOverride?.base64EncodedString() ?? first.base64Data
            let newByteCount = bytesOverride?.count ?? first.byteCount
            let newChecksum = checksumOverride
                ?? bytesOverride.map { PhotoStore.sha256Hex(of: $0) }
                ?? first.checksumSHA256
            photos[0] = PhotoAssetDTO(
                id: first.id, relativePath: first.relativePath, mediaType: first.mediaType,
                byteCount: newByteCount, checksumSHA256: newChecksum,
                createdAt: first.createdAt, base64Data: newBase64
            )
        }
        return BackupPayload(
            categories: payload.categories, suppliers: payload.suppliers, ingredients: payload.ingredients,
            recipes: payload.recipes, menuPlans: payload.menuPlans, menuTemplates: payload.menuTemplates,
            shoppingLists: payload.shoppingLists, photos: photos
        )
    }
}

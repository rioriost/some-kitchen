import Foundation
import SwiftData

public enum BackupServiceError: LocalizedError, Sendable, Equatable {
    case photoReadFailed(relativePath: String, underlying: String)
    case preRestoreSafetyBackupFailed(underlying: String)
    case restoreFailedAndRolledBack(underlying: String)
    case encodingFailed(underlying: String)

    public var errorDescription: String? {
        switch self {
        case .photoReadFailed(let relativePath, _):
            return "バックアップ対象の写真（\(relativePath)）を読み込めませんでした。"
        case .preRestoreSafetyBackupFailed:
            return "復元前の安全バックアップを作成できなかったため、復元を中止しました。既存データはそのまま保持されています。"
        case .restoreFailedAndRolledBack:
            return "バックアップの復元中にエラーが発生したため、変更をすべて取り消しました。既存データはそのまま保持されています。"
        case .encodingFailed:
            return "バックアップデータの生成に失敗しました。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .photoReadFailed(_, let underlying):
            return "対象レシピの写真を確認してから、もう一度バックアップをお試しください。（詳細: \(underlying)）"
        case .preRestoreSafetyBackupFailed(let underlying):
            return "端末の空き容量を確認してから、もう一度復元をお試しください。既存データは変更されていません。（詳細: \(underlying)）"
        case .restoreFailedAndRolledBack(let underlying):
            return "既存データは復元前の状態で保護されています。空き容量とバックアップファイルの内容を確認のうえ再度お試しください。（詳細: \(underlying)）"
        case .encodingFailed(let underlying):
            return "時間をおいて再度バックアップをお試しください。（詳細: \(underlying)）"
        }
    }
}

public struct RestorePreview: Sendable, Equatable {
    public let exportedAt: Date
    public let appVersion: String
    public let summary: BackupSummary

    public init(exportedAt: Date, appVersion: String, summary: BackupSummary) {
        self.exportedAt = exportedAt
        self.appVersion = appVersion
        self.summary = summary
    }
}

public struct BackupExportResult: Sendable {
    public let data: Data
    public let summary: BackupSummary
    public let exportedAt: Date

    public init(data: Data, summary: BackupSummary, exportedAt: Date) {
        self.data = data
        self.summary = summary
        self.exportedAt = exportedAt
    }
}

@MainActor
public final class AtomicBackupService {
    public let container: ModelContainer
    public let photoStore: PhotoStore
    public let preRestoreDirectory: URL
    public let appVersion: String

    public init(
        container: ModelContainer,
        photoStore: PhotoStore,
        preRestoreDirectory: URL? = nil,
        appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    ) {
        self.container = container
        self.photoStore = photoStore
        self.appVersion = appVersion

        if let preRestoreDirectory {
            self.preRestoreDirectory = preRestoreDirectory.standardizedFileURL
        } else {
            let fileManager = FileManager.default
            let appSupport = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? fileManager.temporaryDirectory
            self.preRestoreDirectory = appSupport
                .appendingPathComponent("SomeKitchen", isDirectory: true)
                .appendingPathComponent("PreRestoreBackups", isDirectory: true)
                .standardizedFileURL
        }
    }

    public func exportBackup() async throws -> BackupExportResult {
        let context = ModelContext(container)
        let snapshot: BackupStoreMapper.ExportSnapshot
        do {
            snapshot = try BackupStoreMapper.fetchExportSnapshot(from: context)
        } catch {
            throw BackupServiceError.encodingFailed(underlying: error.localizedDescription)
        }

        let (photoDTOs, totalPhotoBytes) = try await buildPhotoDTOs(from: snapshot.photos)
        let payload = try BackupStoreMapper.buildPayload(from: snapshot, photoDTOs: photoDTOs)
        let exportedAt = Date.now

        let envelope = BackupEnvelope(
            formatVersion: BackupConstants.currentFormatVersion,
            exportedAt: exportedAt,
            appVersion: appVersion,
            data: payload
        )

        let data: Data
        do {
            data = try BackupEnvelope.makeJSONEncoder().encode(envelope)
        } catch {
            throw BackupServiceError.encodingFailed(underlying: error.localizedDescription)
        }

        let summary = BackupSummary(
            formatVersion: envelope.formatVersion,
            exportedAt: exportedAt,
            appVersion: appVersion,
            categoryCount: payload.categories.count,
            supplierCount: payload.suppliers.count,
            ingredientCount: payload.ingredients.count,
            recipeCount: payload.recipes.count,
            menuPlanCount: payload.menuPlans.count,
            menuTemplateCount: payload.menuTemplates.count,
            shoppingListCount: payload.shoppingLists.count,
            photoCount: payload.photos.count,
            totalPhotoBytes: totalPhotoBytes
        )

        return BackupExportResult(data: data, summary: summary, exportedAt: exportedAt)
    }

    public func inspectBackup(rawData: Data) throws -> RestorePreview {
        let validated = try BackupValidator.validate(rawData: rawData)
        return RestorePreview(
            exportedAt: validated.envelope.exportedAt,
            appVersion: validated.envelope.appVersion,
            summary: validated.summary
        )
    }

    public func restoreBackup(
        rawData: Data,
        createPreRestoreSafetyBackup: Bool = true
    ) async throws -> BackupSummary {
        // Phase 1: Validate payload and stage all decoded photos into a temporary directory.
        let validated = try BackupValidator.validate(rawData: rawData)
        let stagingURL = try await photoStore.stageRestorePhotos(
            try validated.envelope.data.photos.map { photo in
                guard let decoded = validated.decodedPhotos[photo.id] else {
                    throw PhotoStoreError.fileNotFound
                }
                return (
                    relativePath: photo.relativePath,
                    data: decoded,
                    expectedSHA256: photo.checksumSHA256
                )
            }
        )

        // Phase 2: Create a pre-restore safety snapshot of current data.
        if createPreRestoreSafetyBackup {
            do {
                _ = try await writePreRestoreSafetyBackup()
            } catch {
                await photoStore.discardStagedPhotos(at: stagingURL)
                throw BackupServiceError.preRestoreSafetyBackupFailed(
                    underlying: error.localizedDescription
                )
            }
        }

        // Phase 3: Transactional SwiftData replace with rollback on any error.
        do {
            try BackupStoreMapper.replaceStoreContents(
                with: validated.envelope.data,
                in: container
            )
        } catch let serviceError as BackupServiceError {
            await photoStore.discardStagedPhotos(at: stagingURL)
            throw serviceError
        } catch {
            await photoStore.discardStagedPhotos(at: stagingURL)
            throw BackupServiceError.restoreFailedAndRolledBack(
                underlying: error.localizedDescription
            )
        }

        // Phase 4: Commit staged photos and garbage-collect obsolete photo files.
        let keepingPaths = Set(validated.envelope.data.photos.map(\.relativePath))
        do {
            try await photoStore.commitStagedPhotos(
                from: stagingURL,
                keepingRelativePaths: keepingPaths
            )
        } catch {
            await photoStore.discardStagedPhotos(at: stagingURL)
            throw BackupServiceError.restoreFailedAndRolledBack(
                underlying: error.localizedDescription
            )
        }

        return validated.summary
    }

    public func listPreRestoreBackups() -> [URL] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: preRestoreDirectory.path) else {
            return []
        }

        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? fileManager.contentsOfDirectory(
            at: preRestoreDirectory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let filtered = urls.filter { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return values?.isRegularFile == true
                && url.pathExtension == BackupConstants.fileExtension
        }

        return filtered.sorted { lhs, rhs in
            let lhsDate = Self.fileTimestamp(for: lhs)
            let rhsDate = Self.fileTimestamp(for: rhs)
            if lhsDate != rhsDate {
                return lhsDate > rhsDate
            }
            return lhs.lastPathComponent > rhs.lastPathComponent
        }
    }
}

// MARK: - Private Helpers

private extension AtomicBackupService {
    func buildPhotoDTOs(from photos: [PhotoAssetEntity]) async throws -> (dtos: [PhotoAssetDTO], totalBytes: Int) {
        let sortedPhotos = photos.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var dtos: [PhotoAssetDTO] = []
        dtos.reserveCapacity(sortedPhotos.count)
        var totalBytes = 0

        for photo in sortedPhotos {
            let rawData: Data
            do {
                rawData = try await photoStore.loadImageData(relativePath: photo.relativePath)
            } catch {
                throw BackupServiceError.photoReadFailed(
                    relativePath: photo.relativePath,
                    underlying: error.localizedDescription
                )
            }

            let actualChecksum = PhotoStore.sha256Hex(of: rawData)
            let expectedChecksum = photo.checksumSHA256
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if !expectedChecksum.isEmpty && actualChecksum != expectedChecksum {
                throw BackupServiceError.photoReadFailed(
                    relativePath: photo.relativePath,
                    underlying: PhotoStoreError.checksumMismatch.localizedDescription
                )
            }

            if photo.byteCount > 0 && rawData.count != photo.byteCount {
                throw BackupServiceError.photoReadFailed(
                    relativePath: photo.relativePath,
                    underlying: "ファイルサイズが記録値と一致しません（記録: \(photo.byteCount)B / 実測: \(rawData.count)B）。"
                )
            }

            totalBytes += rawData.count
            dtos.append(
                PhotoAssetDTO(
                    id: photo.id,
                    relativePath: photo.relativePath,
                    mediaType: photo.mediaType,
                    byteCount: rawData.count,
                    checksumSHA256: actualChecksum,
                    createdAt: photo.createdAt,
                    base64Data: rawData.base64EncodedString()
                )
            )
        }

        return (dtos, totalBytes)
    }

    func writePreRestoreSafetyBackup() async throws -> URL {
        let exportResult = try await exportBackup()
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: preRestoreDirectory,
            withIntermediateDirectories: true
        )

        let filename = Self.preRestoreFilename(date: exportResult.exportedAt)
        let destinationURL = preRestoreDirectory.appendingPathComponent(filename, isDirectory: false)
        try Self.writeAtomically(exportResult.data, to: destinationURL)
        return destinationURL
    }

    static func preRestoreFilename(date: Date = .now) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        let comps = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        let stamp = String(
            format: "%04d%02d%02d-%02d%02d%02d",
            comps.year ?? 0,
            comps.month ?? 0,
            comps.day ?? 0,
            comps.hour ?? 0,
            comps.minute ?? 0,
            comps.second ?? 0
        )
        return "pre-restore-\(stamp)-\(UUID().uuidString).\(BackupConstants.fileExtension)"
    }

    static func writeAtomically(_ data: Data, to destinationURL: URL) throws {
        #if os(iOS)
        let options: Data.WritingOptions = [
            .atomic,
            .completeFileProtectionUntilFirstUserAuthentication
        ]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        try data.write(to: destinationURL, options: options)
    }

    static func fileTimestamp(for url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
        return values?.contentModificationDate ?? values?.creationDate ?? .distantPast
    }
}

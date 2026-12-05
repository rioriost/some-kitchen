import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PhotoStoreError: LocalizedError, Sendable, Equatable {
    case invalidImageData
    case encodingFailed
    case fileNotFound
    case checksumMismatch
    case invalidPath
    case ioFailure(String)

    public var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "画像データを読み込めませんでした。"
        case .encodingFailed:
            return "保存用の画像データを作成できませんでした。"
        case .fileNotFound:
            return "指定された写真ファイルが見つかりません。"
        case .checksumMismatch:
            return "写真データの整合性チェック（SHA-256）に失敗しました。"
        case .invalidPath:
            return "許可されていないファイルパスが指定されました。"
        case .ioFailure(let detail):
            if detail.isEmpty {
                return "写真ファイルの読み書きに失敗しました。"
            }
            return "写真ファイルの読み書きに失敗しました（\(detail)）。"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .invalidImageData:
            return "JPEG・PNG・HEIC などの対応形式の画像を選び直してください。"
        case .encodingFailed:
            return "別の写真を選ぶか、もう一度撮影してください。"
        case .fileNotFound:
            return "写真が削除されている可能性があります。必要に応じて写真を登録し直してください。"
        case .checksumMismatch:
            return "ファイルが破損している可能性があります。別のバックアップファイルでお試しください。"
        case .invalidPath:
            return "アプリが管理する正規の写真データを使用してください。"
        case .ioFailure:
            return "端末の空き容量を確認し、時間をおいて再度お試しください。"
        }
    }
}

public struct StoredPhotoInfo: Sendable, Equatable {
    public let id: UUID
    public let relativePath: String
    public let mediaType: String
    public let byteCount: Int
    public let checksumSHA256: String

    public init(
        id: UUID,
        relativePath: String,
        mediaType: String,
        byteCount: Int,
        checksumSHA256: String
    ) {
        self.id = id
        self.relativePath = relativePath
        self.mediaType = mediaType
        self.byteCount = byteCount
        self.checksumSHA256 = checksumSHA256
    }
}

public actor PhotoStore {
    nonisolated public let baseDirectory: URL
    nonisolated public let thumbnailDirectory: URL

    public init(baseDirectory: URL? = nil, thumbnailDirectory: URL? = nil) {
        let fileManager = FileManager.default
        if let baseDirectory {
            self.baseDirectory = baseDirectory.standardizedFileURL
        } else {
            let appSupport = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? fileManager.temporaryDirectory
            self.baseDirectory = appSupport
                .appendingPathComponent("SomeKitchen", isDirectory: true)
                .appendingPathComponent("Photos", isDirectory: true)
                .standardizedFileURL
        }

        if let thumbnailDirectory {
            self.thumbnailDirectory = thumbnailDirectory.standardizedFileURL
        } else {
            let caches = fileManager.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            ).first ?? fileManager.temporaryDirectory
            self.thumbnailDirectory = caches
                .appendingPathComponent("SomeKitchen", isDirectory: true)
                .appendingPathComponent("Thumbnails", isDirectory: true)
                .standardizedFileURL
        }
    }

    public func saveImageData(
        _ rawData: Data,
        id: UUID = UUID(),
        maxPixelDimension: Int = 2048,
        jpegQuality: Double = 0.85
    ) throws -> StoredPhotoInfo {
        let cgImage = try Self.decodeDownscaledImage(
            from: rawData,
            maxPixelDimension: maxPixelDimension
        )
        let encodedData = try Self.encodeCleanJPEG(
            cgImage,
            compressionQuality: jpegQuality
        )
        let checksum = Self.sha256Hex(of: encodedData)
        let relativePath = "\(id.uuidString).jpg"
        let destinationURL = try resolvedURL(for: relativePath, inside: baseDirectory)

        try ensureDirectoryExists(baseDirectory)
        do {
            try Self.writeAtomically(encodedData, to: destinationURL)
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw PhotoStoreError.ioFailure(error.localizedDescription)
        }

        removeCachedThumbnails(for: relativePath)

        return StoredPhotoInfo(
            id: id,
            relativePath: relativePath,
            mediaType: UTType.jpeg.preferredMIMEType ?? "image/jpeg",
            byteCount: encodedData.count,
            checksumSHA256: checksum
        )
    }

    public func loadImageData(relativePath: String) throws -> Data {
        let fileURL = try resolvedURL(for: relativePath, inside: baseDirectory)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw PhotoStoreError.fileNotFound
        }
        do {
            return try Data(contentsOf: fileURL)
        } catch {
            throw PhotoStoreError.ioFailure(error.localizedDescription)
        }
    }

    public func loadThumbnailData(
        relativePath: String,
        maxPixelDimension: Int = 360
    ) throws -> Data {
        let clampedMax = max(1, maxPixelDimension)
        let sourceURL = try resolvedURL(for: relativePath, inside: baseDirectory)
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw PhotoStoreError.fileNotFound
        }

        let cacheURL = thumbnailCacheURL(for: relativePath, maxPixelDimension: clampedMax)
        if FileManager.default.fileExists(atPath: cacheURL.path),
           let cachedData = try? Data(contentsOf: cacheURL),
           !cachedData.isEmpty {
            return cachedData
        }

        let sourceData: Data
        do {
            sourceData = try Data(contentsOf: sourceURL)
        } catch {
            throw PhotoStoreError.ioFailure(error.localizedDescription)
        }

        let thumbnailImage = try Self.decodeDownscaledImage(
            from: sourceData,
            maxPixelDimension: clampedMax
        )
        let thumbnailData = try Self.encodeCleanJPEG(
            thumbnailImage,
            compressionQuality: 0.80
        )

        do {
            try ensureDirectoryExists(thumbnailDirectory)
            try Self.writeAtomically(thumbnailData, to: cacheURL)
        } catch {
            try? FileManager.default.removeItem(at: cacheURL)
            throw PhotoStoreError.ioFailure(error.localizedDescription)
        }

        return thumbnailData
    }

    public func deletePhoto(relativePath: String) throws {
        let fileURL = try resolvedURL(for: relativePath, inside: baseDirectory)
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: fileURL.path) {
            do {
                try fileManager.removeItem(at: fileURL)
            } catch {
                throw PhotoStoreError.ioFailure(error.localizedDescription)
            }
        }
        removeCachedThumbnails(for: relativePath)
    }

    public func verifySHA256(of data: Data, expected: String) -> Bool {
        let normalizedExpected = expected
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !normalizedExpected.isEmpty else { return false }
        return Self.sha256Hex(of: data) == normalizedExpected
    }

    public func stageRestorePhotos(
        // swiftlint:disable:next large_tuple
        _ entries: [(relativePath: String, data: Data, expectedSHA256: String)]
    ) throws -> URL {
        let fileManager = FileManager.default
        let stagingDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("SomeKitchen-PhotoStaging-\(UUID().uuidString)", isDirectory: true)
            .standardizedFileURL

        try ensureDirectoryExists(stagingDirectory)

        do {
            for entry in entries {
                _ = try resolvedURL(for: entry.relativePath, inside: baseDirectory)
                let stagedFileURL = try resolvedURL(for: entry.relativePath, inside: stagingDirectory)

                guard verifySHA256(of: entry.data, expected: entry.expectedSHA256) else {
                    throw PhotoStoreError.checksumMismatch
                }
                guard Self.isDecodableImage(entry.data) else {
                    throw PhotoStoreError.invalidImageData
                }

                let parentDirectory = stagedFileURL.deletingLastPathComponent()
                try ensureDirectoryExists(parentDirectory)
                try Self.writeAtomically(entry.data, to: stagedFileURL)
            }
            return stagingDirectory
        } catch let storeError as PhotoStoreError {
            try? fileManager.removeItem(at: stagingDirectory)
            throw storeError
        } catch {
            try? fileManager.removeItem(at: stagingDirectory)
            throw PhotoStoreError.ioFailure(error.localizedDescription)
        }
    }

    public func commitStagedPhotos(
        from stagingDirectory: URL,
        keepingRelativePaths: Set<String>
    ) throws {
        let fileManager = FileManager.default
        let standardizedStaging = stagingDirectory.standardizedFileURL
        guard fileManager.fileExists(atPath: standardizedStaging.path) else {
            throw PhotoStoreError.fileNotFound
        }

        try ensureDirectoryExists(baseDirectory)
        let stagedRelativePaths = try relativeFilePaths(in: standardizedStaging)

        for relativePath in stagedRelativePaths {
            let sourceURL = try resolvedURL(for: relativePath, inside: standardizedStaging)
            let destinationURL = try resolvedURL(for: relativePath, inside: baseDirectory)
            try ensureDirectoryExists(destinationURL.deletingLastPathComponent())

            do {
                let data = try Data(contentsOf: sourceURL)
                try Self.writeAtomically(data, to: destinationURL)
            } catch {
                throw PhotoStoreError.ioFailure(error.localizedDescription)
            }
        }

        _ = try garbageCollect(referencedPaths: keepingRelativePaths)
        clearThumbnailCache()
        try? fileManager.removeItem(at: standardizedStaging)
    }

    public func discardStagedPhotos(at stagingDirectory: URL) {
        let standardizedStaging = stagingDirectory.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardizedStaging.path) else { return }
        try? FileManager.default.removeItem(at: standardizedStaging)
    }

    public func garbageCollect(referencedPaths: Set<String>) throws -> Int {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: baseDirectory.path) else {
            return 0
        }

        let normalizedReferenced = Set(
            referencedPaths.compactMap { path -> String? in
                guard let resolved = try? resolvedURL(for: path, inside: baseDirectory) else {
                    return nil
                }
                return Self.canonicalPath(resolved)
            }
        )

        let existingRelativePaths = try relativeFilePaths(in: baseDirectory)
        var removedCount = 0

        for relativePath in existingRelativePaths {
            let fileURL = baseDirectory.appendingPathComponent(relativePath).standardizedFileURL
            let canonical = Self.canonicalPath(fileURL)
            if !normalizedReferenced.contains(canonical) {
                do {
                    try fileManager.removeItem(at: fileURL)
                    removeCachedThumbnails(for: relativePath)
                    removedCount += 1
                } catch {
                    throw PhotoStoreError.ioFailure(error.localizedDescription)
                }
            }
        }

        return removedCount
    }

    public func clearThumbnailCache() {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: thumbnailDirectory.path) else { return }
        if let contents = try? fileManager.contentsOfDirectory(
            at: thumbnailDirectory,
            includingPropertiesForKeys: nil
        ) {
            for itemURL in contents {
                try? fileManager.removeItem(at: itemURL)
            }
        }
    }

    nonisolated public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Private Helpers

    private func ensureDirectoryExists(_ directory: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: directory.path) {
            return
        }
        do {
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            throw PhotoStoreError.ioFailure(error.localizedDescription)
        }
    }

    private func resolvedURL(for relativePath: String, inside rootDirectory: URL) throws -> URL {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("~"),
              !trimmed.contains("\0"),
              !trimmed.contains("\\") else {
            throw PhotoStoreError.invalidPath
        }

        let pathComponents = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        if pathComponents.contains("..") || pathComponents.contains(".") || pathComponents.contains("") {
            throw PhotoStoreError.invalidPath
        }

        let standardizedRoot = rootDirectory.standardizedFileURL
        let candidateURL = standardizedRoot
            .appendingPathComponent(trimmed, isDirectory: false)
            .standardizedFileURL

        let rootPrefix = Self.directoryPrefix(Self.canonicalPath(standardizedRoot))
        let candidateCanonical = Self.canonicalPath(candidateURL)

        guard candidateCanonical.hasPrefix(rootPrefix),
              candidateCanonical.count > rootPrefix.count else {
            throw PhotoStoreError.invalidPath
        }

        return candidateURL
    }

    private func relativeFilePaths(in directory: URL) throws -> [String] {
        let fileManager = FileManager.default
        let resolvedRoot = directory.standardizedFileURL.resolvingSymlinksInPath()
        let rootPrefix = Self.directoryPrefix(resolvedRoot.path)

        guard let enumerator = fileManager.enumerator(
            at: resolvedRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var paths: [String] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            let resolvedFile = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
            if resolvedFile.hasPrefix(rootPrefix) {
                let relative = String(resolvedFile.dropFirst(rootPrefix.count))
                paths.append(relative)
            }
        }
        return paths
    }

    private func thumbnailPrefix(for relativePath: String) -> String {
        "\(Self.sha256Hex(of: Data(relativePath.utf8)))_"
    }

    private func thumbnailCacheURL(for relativePath: String, maxPixelDimension: Int) -> URL {
        let filename = "\(thumbnailPrefix(for: relativePath))\(maxPixelDimension).jpg"
        return thumbnailDirectory.appendingPathComponent(filename, isDirectory: false)
    }

    private func removeCachedThumbnails(for relativePath: String) {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: thumbnailDirectory.path) else { return }
        let prefix = thumbnailPrefix(for: relativePath)
        guard let items = try? fileManager.contentsOfDirectory(
            at: thumbnailDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for item in items where item.lastPathComponent.hasPrefix(prefix) {
            try? fileManager.removeItem(at: item)
        }
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private static func directoryPrefix(_ path: String) -> String {
        path.hasSuffix("/") ? path : path + "/"
    }

    private static func writeAtomically(_ data: Data, to destinationURL: URL) throws {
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

    private static func isDecodableImage(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            return false
        }
        return CGImageSourceCreateImageAtIndex(source, 0, sourceOptions as CFDictionary) != nil
    }

    private static func decodeDownscaledImage(
        from rawData: Data,
        maxPixelDimension: Int
    ) throws -> CGImage {
        guard !rawData.isEmpty else {
            throw PhotoStoreError.invalidImageData
        }

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(
            rawData as CFData,
            sourceOptions as CFDictionary
        ), CGImageSourceGetCount(source) > 0 else {
            throw PhotoStoreError.invalidImageData
        }

        let clampedLimit = max(1, maxPixelDimension)
        let effectiveMaxPixelSize: Int
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int,
           max(width, height) > 0 {
            effectiveMaxPixelSize = min(max(width, height), clampedLimit)
        } else {
            effectiveMaxPixelSize = clampedLimit
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: effectiveMaxPixelSize
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
            source,
            0,
            thumbnailOptions as CFDictionary
        ) else {
            throw PhotoStoreError.invalidImageData
        }

        return cgImage
    }

    private static func encodeCleanJPEG(
        _ image: CGImage,
        compressionQuality: Double
    ) throws -> Data {
        let clampedQuality = min(max(compressionQuality, 0.1), 1.0)
        let outputData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            outputData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PhotoStoreError.encodingFailed
        }

        // Pass only JPEG compression quality so source EXIF, GPS, TIFF, and IPTC metadata are stripped.
        let destinationProperties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clampedQuality
        ]
        CGImageDestinationAddImage(
            destination,
            image,
            destinationProperties as CFDictionary
        )

        guard CGImageDestinationFinalize(destination) else {
            throw PhotoStoreError.encodingFailed
        }

        return outputData as Data
    }
}

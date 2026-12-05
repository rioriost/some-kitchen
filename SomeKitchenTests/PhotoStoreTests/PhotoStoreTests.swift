import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SomeKitchen

@Suite("PhotoStore Tests")
struct PhotoStoreTests {

    // MARK: - Helpers

    private func makeTestEnvironment() throws -> (root: URL, store: PhotoStore) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SomeKitchen-PhotoStoreTests-\(UUID().uuidString)", isDirectory: true)
        let photosDir = root.appendingPathComponent("Photos", isDirectory: true)
        let thumbsDir = root.appendingPathComponent("Thumbnails", isDirectory: true)
        let store = PhotoStore(baseDirectory: photosDir, thumbnailDirectory: thumbsDir)
        return (root, store)
    }

    private func makeJPEGData(
        width: Int,
        height: Int,
        includeSensitiveMetadata: Bool = false
    ) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            throw PhotoStoreError.encodingFailed
        }

        context.setFillColor(red: 0.14, green: 0.25, blue: 0.42, alpha: 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0.90, green: 0.62, blue: 0.20, alpha: 1.0)
        context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))

        guard let cgImage = context.makeImage() else {
            throw PhotoStoreError.encodingFailed
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw PhotoStoreError.encodingFailed
        }

        var properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.9
        ]
        if includeSensitiveMetadata {
            properties[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: 35.681236,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 139.767125,
                kCGImagePropertyGPSLongitudeRef: "E"
            ] as [CFString: Any]
            properties[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifUserComment: "Secret Kitchen Note",
                kCGImagePropertyExifDateTimeOriginal: "2026:12:05 10:00:00",
                kCGImagePropertyExifLensModel: "iPhone 18 Pro Back Camera"
            ] as [CFString: Any]
            properties[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFMake: "Apple",
                kCGImagePropertyTIFFModel: "iPhone 18 Pro"
            ] as [CFString: Any]
        }

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw PhotoStoreError.encodingFailed
        }

        return output as Data
    }

    private func imageDimensions(of data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (width, height)
    }

    // MARK: - Tests

    @Test("大きな画像（3000x2000）を長辺2048px以下へ縮小保存し、小さい画像は拡大しない")
    func downscalesLargeImageAndPreservesSmallImage() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let largeInput = try makeJPEGData(width: 3000, height: 2000)
        let savedLarge = try await store.saveImageData(largeInput, maxPixelDimension: 2048)
        let loadedLarge = try await store.loadImageData(relativePath: savedLarge.relativePath)

        let largeSize = try #require(imageDimensions(of: loadedLarge))
        #expect(max(largeSize.width, largeSize.height) <= 2048)
        #expect(largeSize.width == 2048)
        #expect(largeSize.height <= 1366 && largeSize.height >= 1365)
        #expect(savedLarge.byteCount == loadedLarge.count)
        #expect(savedLarge.mediaType == "image/jpeg")

        let smallInput = try makeJPEGData(width: 640, height: 480)
        let savedSmall = try await store.saveImageData(smallInput, maxPixelDimension: 2048)
        let loadedSmall = try await store.loadImageData(relativePath: savedSmall.relativePath)

        let smallSize = try #require(imageDimensions(of: loadedSmall))
        #expect(smallSize.width == 640)
        #expect(smallSize.height == 480)
    }

    @Test("保存時にGPS・EXIF・TIFFの個人情報メタデータを除去する")
    func stripsGPSAndEXIFMetadataOnSave() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let inputWithMetadata = try makeJPEGData(
            width: 1200,
            height: 900,
            includeSensitiveMetadata: true
        )

        // Confirm input actually carries GPS/EXIF/TIFF metadata before saving.
        let inputSource = try #require(CGImageSourceCreateWithData(inputWithMetadata as CFData, nil))
        let inputProps = try #require(
            CGImageSourceCopyPropertiesAtIndex(inputSource, 0, nil) as? [CFString: Any]
        )
        #expect(inputProps[kCGImagePropertyGPSDictionary] != nil)
        #expect(inputProps[kCGImagePropertyExifDictionary] != nil)
        #expect(inputProps[kCGImagePropertyTIFFDictionary] != nil)

        let info = try await store.saveImageData(inputWithMetadata)
        let savedData = try await store.loadImageData(relativePath: info.relativePath)

        let outputSource = try #require(CGImageSourceCreateWithData(savedData as CFData, nil))
        let outputProps = try #require(
            CGImageSourceCopyPropertiesAtIndex(outputSource, 0, nil) as? [CFString: Any]
        )

        #expect(outputProps[kCGImagePropertyGPSDictionary] == nil)

        if let exif = outputProps[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            #expect(exif[kCGImagePropertyExifUserComment] == nil)
            #expect(exif[kCGImagePropertyExifDateTimeOriginal] == nil)
            #expect(exif[kCGImagePropertyExifLensModel] == nil)
        }
        if let tiff = outputProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            #expect(tiff[kCGImagePropertyTIFFMake] == nil)
            #expect(tiff[kCGImagePropertyTIFFModel] == nil)
        }
    }

    @Test("SHA-256検証で一致を受け入れ、不一致を拒否する")
    func verifiesSHA256AndRejectsMismatch() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let imageData = try makeJPEGData(width: 800, height: 600)
        let info = try await store.saveImageData(imageData)
        let savedData = try await store.loadImageData(relativePath: info.relativePath)

        #expect(await store.verifySHA256(of: savedData, expected: info.checksumSHA256))
        #expect(await store.verifySHA256(of: savedData, expected: info.checksumSHA256.uppercased()))
        #expect(await !store.verifySHA256(of: savedData, expected: String(repeating: "0", count: 64)))
        #expect(await !store.verifySHA256(of: savedData, expected: ""))

        await #expect(throws: PhotoStoreError.checksumMismatch) {
            _ = try await store.stageRestorePhotos([
                (
                    relativePath: info.relativePath,
                    data: savedData,
                    expectedSHA256: String(repeating: "f", count: 64)
                )
            ])
        }
    }

    @Test("サムネイルをキャッシュし、キャッシュ削除後に再生成できる")
    func cachesAndRegeneratesThumbnailAfterCacheClear() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let input = try makeJPEGData(width: 1600, height: 1200)
        let info = try await store.saveImageData(input)

        let firstThumbnail = try await store.loadThumbnailData(
            relativePath: info.relativePath,
            maxPixelDimension: 360
        )
        let firstDimensions = try #require(imageDimensions(of: firstThumbnail))
        #expect(max(firstDimensions.width, firstDimensions.height) <= 360)

        let cachedFilesBeforeClear = try FileManager.default.contentsOfDirectory(
            at: store.thumbnailDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(!cachedFilesBeforeClear.isEmpty)

        await store.clearThumbnailCache()
        let cachedFilesAfterClear = try FileManager.default.contentsOfDirectory(
            at: store.thumbnailDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(cachedFilesAfterClear.isEmpty)

        let regenerated = try await store.loadThumbnailData(
            relativePath: info.relativePath,
            maxPixelDimension: 360
        )
        let regeneratedDimensions = try #require(imageDimensions(of: regenerated))
        #expect(max(regeneratedDimensions.width, regeneratedDimensions.height) <= 360)
        #expect(regenerated == firstThumbnail)

        let cachedFilesAfterRegen = try FileManager.default.contentsOfDirectory(
            at: store.thumbnailDirectory,
            includingPropertiesForKeys: nil
        )
        #expect(!cachedFilesAfterRegen.isEmpty)
    }

    @Test("パストラバーサル（../evil.jpg 等）を全操作で拒否する")
    func rejectsPathTraversalAttempts() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let sampleData = try makeJPEGData(width: 200, height: 200)
        let sampleHash = PhotoStore.sha256Hex(of: sampleData)
        let evilPaths = [
            "../evil.jpg",
            "../../etc/passwd",
            "/etc/passwd",
            "sub/../../evil.jpg",
            ".",
            "",
            "folder\\evil.jpg"
        ]

        for badPath in evilPaths {
            await #expect(throws: PhotoStoreError.invalidPath) {
                _ = try await store.loadImageData(relativePath: badPath)
            }
            await #expect(throws: PhotoStoreError.invalidPath) {
                _ = try await store.loadThumbnailData(relativePath: badPath)
            }
            await #expect(throws: PhotoStoreError.invalidPath) {
                try await store.deletePhoto(relativePath: badPath)
            }
            await #expect(throws: PhotoStoreError.invalidPath) {
                _ = try await store.stageRestorePhotos([
                    (relativePath: badPath, data: sampleData, expectedSHA256: sampleHash)
                ])
            }
        }
    }

    @Test("ステージング復元・コミット・破棄・孤立ファイル回収が正しく動作する")
    func stagesCommitsDiscardsAndGarbageCollects() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let photoA = try await store.saveImageData(try makeJPEGData(width: 400, height: 300))
        let photoB = try await store.saveImageData(try makeJPEGData(width: 500, height: 400))
        _ = try await store.loadThumbnailData(relativePath: photoA.relativePath)

        // Stage and discard without touching existing base photos.
        let discardedData = try makeJPEGData(width: 300, height: 300)
        let discardedDir = try await store.stageRestorePhotos([
            (
                relativePath: "\(UUID().uuidString).jpg",
                data: discardedData,
                expectedSHA256: PhotoStore.sha256Hex(of: discardedData)
            )
        ])
        #expect(FileManager.default.fileExists(atPath: discardedDir.path))
        await store.discardStagedPhotos(at: discardedDir)
        #expect(!FileManager.default.fileExists(atPath: discardedDir.path))
        _ = try await store.loadImageData(relativePath: photoA.relativePath)

        // Stage replacement for B and new photo C, then commit dropping A.
        let replacementBData = try makeJPEGData(width: 600, height: 450)
        let newCPath = "\(UUID().uuidString).jpg"
        let newCData = try makeJPEGData(width: 320, height: 240)

        let stagingDir = try await store.stageRestorePhotos([
            (
                relativePath: photoB.relativePath,
                data: replacementBData,
                expectedSHA256: PhotoStore.sha256Hex(of: replacementBData)
            ),
            (
                relativePath: newCPath,
                data: newCData,
                expectedSHA256: PhotoStore.sha256Hex(of: newCData)
            )
        ])

        try await store.commitStagedPhotos(
            from: stagingDir,
            keepingRelativePaths: [photoB.relativePath, newCPath]
        )

        #expect(!FileManager.default.fileExists(atPath: stagingDir.path))
        #expect(try await store.loadImageData(relativePath: photoB.relativePath) == replacementBData)
        #expect(try await store.loadImageData(relativePath: newCPath) == newCData)
        await #expect(throws: PhotoStoreError.fileNotFound) {
            _ = try await store.loadImageData(relativePath: photoA.relativePath)
        }

        // Thumbnail cache must be cleared on commit.
        let thumbsAfterCommit = (try? FileManager.default.contentsOfDirectory(
            at: store.thumbnailDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        #expect(thumbsAfterCommit.isEmpty)

        // Create an orphan file and verify garbageCollect removes only orphans.
        let orphanURL = store.baseDirectory.appendingPathComponent("orphan-extra.jpg")
        try Data([0xFF, 0xD8, 0xFF]).write(to: orphanURL)

        let removed = try await store.garbageCollect(referencedPaths: [photoB.relativePath])
        #expect(removed == 2) // newCPath + orphan-extra.jpg
        #expect(!FileManager.default.fileExists(atPath: orphanURL.path))
        _ = try await store.loadImageData(relativePath: photoB.relativePath)
    }

    @Test("不正な画像データの保存・ステージング時に孤立ファイルを一切残さない")
    func invalidImageDataLeavesZeroOrphanFiles() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        let invalidPayloads = [
            Data(),
            Data("not an image".utf8),
            Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]) // truncated JPEG header
        ]

        for payload in invalidPayloads {
            await #expect(throws: PhotoStoreError.invalidImageData) {
                _ = try await store.saveImageData(payload)
            }
        }

        let baseFiles = (try? FileManager.default.contentsOfDirectory(
            at: store.baseDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        #expect(baseFiles.isEmpty)

        let corruptedBytes = Data("corrupted-photo-bytes".utf8)
        let corruptedHash = PhotoStore.sha256Hex(of: corruptedBytes)
        await #expect(throws: PhotoStoreError.invalidImageData) {
            _ = try await store.stageRestorePhotos([
                (
                    relativePath: "\(UUID().uuidString).jpg",
                    data: corruptedBytes,
                    expectedSHA256: corruptedHash
                )
            ])
        }
    }

    @Test("削除操作は存在しないファイルでもエラーにせず、日本語エラー文言を備える")
    func deleteMissingPhotoIsIdempotentAndErrorsHaveJapaneseMessages() async throws {
        let (root, store) = try makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: root) }

        try await store.deletePhoto(relativePath: "non-existent-\(UUID().uuidString).jpg")

        let errors: [PhotoStoreError] = [
            .invalidImageData,
            .encodingFailed,
            .fileNotFound,
            .checksumMismatch,
            .invalidPath,
            .ioFailure("書き込み不可")
        ]
        for error in errors {
            let desc = try #require(error.errorDescription)
            let recovery = try #require(error.recoverySuggestion)
            #expect(!desc.isEmpty)
            #expect(!recovery.isEmpty)
        }
    }

    @Test("DecimalTextFieldの全角数字・小数点正規化とPresentedErrorのメッセージ整形")
    func decimalNormalizationAndPresentedErrorFormatting() {
        #expect(DecimalTextField.normalizeNumericText("１２３．４５") == "123.45")
        #expect(DecimalTextField.normalizeNumericText("０。５") == "0.5")
        #expect(DecimalTextField.normalizeNumericText("１，２００．５") == "1200.5")
        #expect(DecimalTextField.parseDecimal(from: "２．５") == Decimal(string: "2.5"))
        #expect(DecimalTextField.parseDecimal(from: "０") == Decimal(0))
        #expect(DecimalTextField.parseDecimal(from: "") == nil)
        #expect(DecimalTextField.parseDecimal(from: ".") == nil)

        let presented = PresentedError(error: PhotoStoreError.checksumMismatch)
        #expect(presented.fullMessage.contains("SHA-256"))
        #expect(presented.fullMessage.contains("バックアップ"))
    }
}

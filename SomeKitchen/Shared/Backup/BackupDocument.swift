import Foundation
import SwiftUI
import UniformTypeIdentifiers

public extension UTType {
    static let someKitchenBackup = UTType(
        exportedAs: BackupConstants.utTypeIdentifier,
        conformingTo: .json
    )
}

public struct BackupDocument: FileDocument {
    public static var readableContentTypes: [UTType] {
        [.someKitchenBackup, .json]
    }

    public static var writableContentTypes: [UTType] {
        [.someKitchenBackup]
    }

    public var data: Data

    public init(data: Data = Data()) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        guard let fileData = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = fileData
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

public struct BackupPreferences: Sendable {
    public static let lastBackupDateKey = "jp.nishigata.somekitchen.backup.lastBackupDate"
    public static let defaultExcludeStaplesKey = "jp.nishigata.somekitchen.settings.defaultExcludeStaples"

    public let suiteName: String?

    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults {
        if let suiteName, let suiteDefaults = UserDefaults(suiteName: suiteName) {
            return suiteDefaults
        }
        return .standard
    }

    public var lastBackupDate: Date? {
        get {
            defaults.object(forKey: Self.lastBackupDateKey) as? Date
        }
        nonmutating set {
            if let newValue {
                defaults.set(newValue, forKey: Self.lastBackupDateKey)
            } else {
                defaults.removeObject(forKey: Self.lastBackupDateKey)
            }
        }
    }

    public var defaultExcludeStaples: Bool {
        get {
            defaults.bool(forKey: Self.defaultExcludeStaplesKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: Self.defaultExcludeStaplesKey)
        }
    }

    public static func suggestedFilename(date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let timestamp = formatter.string(from: date)
        return "some-kitchen-backup-\(timestamp).\(BackupConstants.fileExtension)"
    }
}

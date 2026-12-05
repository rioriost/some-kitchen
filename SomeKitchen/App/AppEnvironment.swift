import Foundation
import Observation
import SwiftData

public enum AppTab: Hashable, Sendable {
    case recipes
    case menuPlan
    case shopping
}

@MainActor
@Observable
public final class AppEnvironment {
    public var selectedTab: AppTab = .recipes
    public var activeBusinessDate: BusinessDate = .today()
    public var isPresentingSettings: Bool = false
    public var dataVersion: Int = 0

    public let container: ModelContainer
    public let photoStore: PhotoStore
    public let backupService: AtomicBackupService
    public let preferences: BackupPreferences

    public init(
        container: ModelContainer,
        photoStore: PhotoStore = PhotoStore(),
        preferences: BackupPreferences = BackupPreferences(),
        initialBusinessDate: BusinessDate = .today()
    ) {
        self.container = container
        self.photoStore = photoStore
        self.preferences = preferences
        self.activeBusinessDate = initialBusinessDate
        self.backupService = AtomicBackupService(container: container, photoStore: photoStore)
    }

    public func openShoppingList(for date: BusinessDate) {
        activeBusinessDate = date
        selectedTab = .shopping
    }

    public func openSettings() {
        isPresentingSettings = true
    }

    public func notifyDataDidChange() {
        dataVersion &+= 1
    }
}

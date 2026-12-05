import SwiftData
import SwiftUI

enum SettingsFormatting {
    static func backupTimestamp(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BusinessDate.storeTimeZone
        let components = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: date
        )
        if let year = components.year,
           let month = components.month,
           let day = components.day,
           let hour = components.hour,
           let minute = components.minute {
            let paddedMinute = String(format: "%02d", minute)
            return "\(year)年\(month)月\(day)日 \(hour):\(paddedMinute)"
        }
        return date.formatted(.dateTime.locale(Locale(identifier: "ja_JP")))
    }

    static var appVersionString: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static var appBuildString: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    static var versionDisplayString: String {
        "v\(appVersionString) (\(appBuildString))"
    }
}

public struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var defaultExcludeStaples: Bool = false
    @State private var lastBackupDate: Date?
    @State private var isConfirmingSampleSeed: Bool = false
    @State private var isShowingSampleSeedSuccess: Bool = false
    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                managementSection
                shoppingPreferencesSection
                backupSection
                sampleDataSection
                appInfoSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") {
                        dismiss()
                    }
                    .accessibilityIdentifier("settings.closeButton")
                }
            }
            .onAppear {
                syncPreferences()
            }
            .onChange(of: appEnvironment.dataVersion) { _, _ in
                syncPreferences()
            }
            .alert("サンプルデータを読み込みますか？", isPresented: $isConfirmingSampleSeed) {
                Button("キャンセル", role: .cancel) {}
                Button("読み込む") {
                    loadSampleData()
                }
            } message: {
                Text("定番の和食レシピや食材・仕入先・本日のメニュー例を追加します。同じ名前の既存データは上書きされません。")
            }
            .alert("サンプルデータを読み込みました", isPresented: $isShowingSampleSeedSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("レシピ・食材・仕入先・営業日メニューのサンプルデータを追加しました。")
            }
            .errorAlert($presentedError)
        }
    }

    private var managementSection: some View {
        Section("マスター管理") {
            NavigationLink {
                IngredientMasterView()
            } label: {
                Label("食材管理", systemImage: "carrot")
            }
            .accessibilityIdentifier("settings.ingredientsLink")

            NavigationLink {
                CategoryMasterView()
            } label: {
                Label("カテゴリ管理", systemImage: "folder")
            }
            .accessibilityIdentifier("settings.categoriesLink")

            NavigationLink {
                SupplierMasterView()
            } label: {
                Label("仕入先管理", systemImage: "storefront")
            }
            .accessibilityIdentifier("settings.suppliersLink")
        }
    }

    private var shoppingPreferencesSection: some View {
        Section {
            Toggle("常備品を既定で除外", isOn: defaultExcludeStaplesBinding)
                .accessibilityIdentifier("settings.defaultExcludeStaplesToggle")
        } header: {
            Text("買い物設定")
        } footer: {
            Text("オンにすると、新規買い物リスト生成時に常備品食材を自動でスキップします（品目ごとに個別変更できます）。")
        }
    }

    private var backupSection: some View {
        Section("データ保護・バックアップ") {
            NavigationLink {
                BackupRestoreView()
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("バックアップと復元")
                        Text(lastBackupSummaryText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "externaldrive.badge.icloud")
                }
                .padding(.vertical, 2)
            }
            .accessibilityIdentifier("settings.backupLink")
        }
    }

    private var sampleDataSection: some View {
        Section {
            Button {
                isConfirmingSampleSeed = true
            } label: {
                Label("サンプルデータを読み込む", systemImage: "tray.and.arrow.down")
            }
            .accessibilityIdentifier("settings.loadSampleDataButton")
        } header: {
            Text("試用・サンプルデータ")
        } footer: {
            Text("アプリの操作感を試すための汎用的な和食レシピと食材例を追加します。")
        }
    }

    private var appInfoSection: some View {
        Section("アプリ情報") {
            NavigationLink {
                AboutView()
            } label: {
                LabeledContent("染の台所帖について", value: SettingsFormatting.versionDisplayString)
            }
            .accessibilityIdentifier("settings.aboutLink")
        }
    }

    private var defaultExcludeStaplesBinding: Binding<Bool> {
        Binding(
            get: { defaultExcludeStaples },
            set: { newValue in
                defaultExcludeStaples = newValue
                appEnvironment.preferences.defaultExcludeStaples = newValue
            }
        )
    }

    private var lastBackupSummaryText: String {
        if let lastBackupDate {
            return "最終バックアップ: \(SettingsFormatting.backupTimestamp(lastBackupDate))"
        }
        return "最終バックアップ: 未作成"
    }

    private func syncPreferences() {
        defaultExcludeStaples = appEnvironment.preferences.defaultExcludeStaples
        lastBackupDate = appEnvironment.preferences.lastBackupDate
    }

    private func loadSampleData() {
        do {
            try SampleDataSeeder.seedSampleData(
                context: modelContext,
                referenceDate: appEnvironment.activeBusinessDate
            )
            appEnvironment.notifyDataDidChange()
            isShowingSampleSeedSuccess = true
        } catch {
            presentedError = PresentedError(
                error: error,
                title: "サンプルデータの読み込みに失敗しました"
            )
        }
    }
}

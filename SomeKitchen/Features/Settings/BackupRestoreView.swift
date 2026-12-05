import Foundation
import SwiftUI
import UniformTypeIdentifiers

public struct BackupRestoreView: View {
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var lastBackupDate: Date?
    @State private var safetyBackupCount: Int = 0

    @State private var isPreparingExport: Bool = false
    @State private var isExporting: Bool = false
    @State private var exportDocument: BackupDocument?
    @State private var exportFilename: String = BackupPreferences.suggestedFilename()
    @State private var lastExportSummary: BackupSummary?
    @State private var exportSuccessMessage: String?

    @State private var isImporting: Bool = false
    @State private var isInspectingImport: Bool = false
    @State private var pendingRestore: PendingRestore?
    @State private var pendingRestoreCompletionSummary: BackupSummary?
    @State private var completedRestoreSummary: BackupSummary?

    @State private var presentedError: PresentedError?

    public init() {}

    public var body: some View {
        List {
            statusSection
            exportSection
            restoreSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("バックアップと復元")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            refreshStatus()
        }
        .onChange(of: appEnvironment.dataVersion) { _, _ in
            refreshStatus()
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .someKitchenBackup,
            defaultFilename: exportFilename
        ) { result in
            handleExportCompletion(result)
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.someKitchenBackup, .json]
        ) { result in
            handleImportSelection(result)
        }
        .sheet(
            item: $pendingRestore,
            onDismiss: {
                if let summary = pendingRestoreCompletionSummary {
                    pendingRestoreCompletionSummary = nil
                    completedRestoreSummary = summary
                }
            },
            content: { pending in
                RestoreConfirmationSheet(pending: pending) { summary in
                    refreshStatus()
                    appEnvironment.notifyDataDidChange()
                    pendingRestoreCompletionSummary = summary
                    pendingRestore = nil
                }
            }
        )
        .alert(
            "バックアップを書き出しました",
            isPresented: Binding(
                get: { exportSuccessMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        exportSuccessMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                exportSuccessMessage = nil
            }
        } message: {
            Text(exportSuccessMessage ?? "")
        }
        .alert(
            "復元が完了しました",
            isPresented: Binding(
                get: { completedRestoreSummary != nil },
                set: { isPresented in
                    if !isPresented {
                        completedRestoreSummary = nil
                    }
                }
            ),
            presenting: completedRestoreSummary
        ) { _ in
            Button("OK", role: .cancel) {
                completedRestoreSummary = nil
            }
        } message: { summary in
            Text(restoreCompletionText(for: summary))
        }
        .errorAlert($presentedError)
    }

    private var statusSection: some View {
        Section {
            LabeledContent("最終バックアップ") {
                if let lastBackupDate {
                    Text(SettingsFormatting.backupTimestamp(lastBackupDate))
                        .foregroundStyle(.primary)
                } else {
                    Text("未作成")
                        .foregroundStyle(.secondary)
                }
            }

            LabeledContent("復元前の安全バックアップ") {
                Text("\(safetyBackupCount)件")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("保護状況")
        } footer: {
            Text("復元を実行する直前の状態は端末内に自動で安全バックアップとして保存されます。機種変更や紛失に備え、定期的な書き出しをおすすめします。")
        }
    }

    private var exportSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
                    .accessibilityHidden(true)

                Text(
                    "バックアップファイルにはお店のレシピ情報が含まれ、初版では暗号化されません。"
                    + "iCloud Driveや信頼できる保存先で安全に管理してください。"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)

            Button {
                startExport()
            } label: {
                HStack(spacing: 10) {
                    if isPreparingExport {
                        ProgressView()
                    } else {
                        Image(systemName: "square.and.arrow.up")
                    }
                    Text(isPreparingExport ? "バックアップを作成しています…" : "バックアップを書き出す")
                        .fontWeight(.medium)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(isPreparingExport || isInspectingImport)
            .accessibilityIdentifier("backup.exportButton")
        } header: {
            Text("バックアップの書き出し")
        } footer: {
            Text("すべてのレシピ・写真・食材・カテゴリ・仕入先・営業日メニュー・買い物リストを1つのファイル（.\(BackupConstants.fileExtension)）に保存します。")
        }
    }

    private var restoreSection: some View {
        Section {
            Button {
                isImporting = true
            } label: {
                HStack(spacing: 10) {
                    if isInspectingImport {
                        ProgressView()
                    } else {
                        Image(systemName: "square.and.arrow.down")
                    }
                    Text(isInspectingImport ? "ファイルを検証しています…" : "バックアップから復元")
                        .fontWeight(.medium)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(isPreparingExport || isInspectingImport)
            .accessibilityIdentifier("backup.importButton")
        } header: {
            Text("バックアップからの復元")
        } footer: {
            Text("選択したファイルの整合性と件数を確認してから復元します。不正なファイルの場合は既存データを変更しません。")
        }
    }

    private func refreshStatus() {
        lastBackupDate = appEnvironment.preferences.lastBackupDate
        safetyBackupCount = appEnvironment.backupService.listPreRestoreBackups().count
    }

    private func startExport() {
        isPreparingExport = true
        Task {
            do {
                let result = try await appEnvironment.backupService.exportBackup()
                exportDocument = BackupDocument(data: result.data)
                exportFilename = BackupPreferences.suggestedFilename()
                lastExportSummary = result.summary
                isPreparingExport = false
                isExporting = true
            } catch {
                isPreparingExport = false
                presentedError = PresentedError(
                    error: error,
                    title: "バックアップを作成できませんでした"
                )
            }
        }
    }

    private func handleExportCompletion(_ result: Result<URL, any Error>) {
        exportDocument = nil
        switch result {
        case .success(let savedURL):
            appEnvironment.preferences.lastBackupDate = .now
            refreshStatus()
            appEnvironment.notifyDataDidChange()

            if let summary = lastExportSummary {
                exportSuccessMessage = "「\(savedURL.lastPathComponent)」を保存しました。\n"
                    + "レシピ \(summary.recipeCount)件・食材 \(summary.ingredientCount)件・写真 \(summary.photoCount)件を含みます。"
            } else {
                exportSuccessMessage = "「\(savedURL.lastPathComponent)」を保存しました。"
            }
            lastExportSummary = nil

        case .failure(let error):
            lastExportSummary = nil
            guard !Self.isUserCancelled(error) else { return }
            presentedError = PresentedError(
                error: error,
                title: "バックアップを書き出せませんでした"
            )
        }
    }

    private func handleImportSelection(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            inspectSelectedBackup(at: url)
        case .failure(let error):
            guard !Self.isUserCancelled(error) else { return }
            presentedError = PresentedError(
                error: error,
                title: "バックアップファイルを開けませんでした"
            )
        }
    }

    private func inspectSelectedBackup(at url: URL) {
        isInspectingImport = true
        Task {
            do {
                let rawData = try await Task.detached(priority: .userInitiated) {
                    try Self.readSecurityScopedData(from: url)
                }.value
                let preview = try appEnvironment.backupService.inspectBackup(rawData: rawData)
                isInspectingImport = false
                pendingRestore = PendingRestore(
                    rawData: rawData,
                    preview: preview,
                    filename: url.lastPathComponent
                )
            } catch {
                isInspectingImport = false
                presentedError = PresentedError(
                    error: error,
                    title: "バックアップファイルを読み込めませんでした"
                )
            }
        }
    }

    private func restoreCompletionText(for summary: BackupSummary) -> String {
        "以下のデータを復元しました。\n"
            + "・レシピ: \(summary.recipeCount)件\n"
            + "・食材: \(summary.ingredientCount)件\n"
            + "・営業日メニュー: \(summary.menuPlanCount)件\n"
            + "・買い物リスト: \(summary.shoppingListCount)件\n"
            + "・写真: \(summary.photoCount)件"
    }

    nonisolated private static func readSecurityScopedData(from url: URL) throws -> Data {
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let fileSize = values.fileSize,
           fileSize > BackupConstants.maxPayloadBytes {
            throw BackupValidationError.payloadTooLarge(
                actualBytes: fileSize,
                maxBytes: BackupConstants.maxPayloadBytes
            )
        }

        return try Data(contentsOf: url, options: [.mappedIfSafe])
    }

    private static func isUserCancelled(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain
            && nsError.code == CocoaError.userCancelled.rawValue
    }
}

// MARK: - Restore Preview & Confirmation Sheet

private struct PendingRestore: Identifiable {
    let id = UUID()
    let rawData: Data
    let preview: RestorePreview
    let filename: String
}

private struct RestoreConfirmationSheet: View {
    let pending: PendingRestore
    let onRestored: (BackupSummary) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var isRestoring: Bool = false
    @State private var presentedError: PresentedError?

    var body: some View {
        NavigationStack {
            List {
                metadataSection
                countsSection
                warningAndActionSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("復元の確認")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isRestoring)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", role: .cancel) {
                        dismiss()
                    }
                    .disabled(isRestoring)
                    .accessibilityIdentifier("backup.cancelRestoreButton")
                }
            }
            .errorAlert($presentedError)
        }
    }

    private var metadataSection: some View {
        Section("バックアップ情報") {
            LabeledContent("ファイル名", value: pending.filename)
            LabeledContent(
                "エクスポート日時",
                value: SettingsFormatting.backupTimestamp(pending.preview.exportedAt)
            )
            LabeledContent("アプリバージョン", value: pending.preview.appVersion)
        }
    }

    private var countsSection: some View {
        let summary = pending.preview.summary
        return Section("復元されるデータ件数") {
            LabeledContent("レシピ件数", value: "\(summary.recipeCount)件")
            LabeledContent("食材件数", value: "\(summary.ingredientCount)件")
            LabeledContent("営業日メニュー件数", value: "\(summary.menuPlanCount)件")
            LabeledContent("買い物リスト件数", value: "\(summary.shoppingListCount)件")
            LabeledContent("写真件数", value: "\(summary.photoCount)件")
            LabeledContent("カテゴリ件数", value: "\(summary.categoryCount)件")
            LabeledContent("仕入先件数", value: "\(summary.supplierCount)件")
        }
    }

    private var warningAndActionSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .padding(.top, 2)
                    .accessibilityHidden(true)

                Text("現在のデータをすべて置き換えます。実行前に現在の状態の安全バックアップを端末内に自動保存します。")
                    .font(.footnote)
                    .foregroundStyle(.primary)
            }
            .padding(.vertical, 2)

            Button(role: .destructive) {
                executeRestore()
            } label: {
                HStack(spacing: 10) {
                    if isRestoring {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    Text(isRestoring ? "データを復元しています…" : "全データを置き換えて復元")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(isRestoring)
            .accessibilityIdentifier("backup.confirmRestoreButton")
        }
    }

    private func executeRestore() {
        isRestoring = true
        Task {
            do {
                let summary = try await appEnvironment.backupService.restoreBackup(
                    rawData: pending.rawData
                )
                isRestoring = false
                onRestored(summary)
            } catch {
                isRestoring = false
                presentedError = PresentedError(
                    error: error,
                    title: "復元できませんでした"
                )
            }
        }
    }
}

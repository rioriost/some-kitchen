import SwiftUI

public struct AboutView: View {
    public init() {}

    public var body: some View {
        List {
            headerSection
            offlinePolicySection
            backupRecommendationSection
            somemaruNoticeSection
        }
        .listStyle(.insetGrouped)
        .navigationTitle("染の台所帖について")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var headerSection: some View {
        Section {
            VStack(spacing: 12) {
                SomemaruView(size: 88, isDecorative: true)
                    .accessibilityHidden(true)

                Text("染の台所帖")
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)

                Text("バージョン \(SettingsFormatting.appVersionString)（ビルド \(SettingsFormatting.appBuildString)）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
    }

    private var offlinePolicySection: some View {
        Section("オフライン完結・ローカル保存") {
            InfoCardRow(
                systemImage: "iphone.gen3",
                title: "端末内だけで完結",
                description: "レシピ・写真・営業日メニュー・買い物リストはすべて端末内に保存され、電波の届きにくい市場や店内でもそのまま使えます。"
            )

            InfoCardRow(
                systemImage: "hand.raised.fill",
                title: "外部送信・広告・トラッキングなし",
                description: "大切なレシピや仕入れ情報を外部サーバーへ送信することはありません。広告表示や行動トラッキングも行いません。"
            )
        }
    }

    private var backupRecommendationSection: some View {
        Section("バックアップのおすすめ") {
            InfoCardRow(
                systemImage: "externaldrive.badge.checkmark",
                title: "アンインストール・機種変更時の復旧に備えて",
                description: "データは端末内のみに保存されるため、アプリの削除や端末の故障・機種変更に備えて、設定の「バックアップと復元」から定期的に書き出して保管してください。"
            )
        }
    }

    private var somemaruNoticeSection: some View {
        Section("マスコット「そめまる」について") {
            InfoCardRow(
                systemImage: "paintbrush",
                title: "プレースホルダ表示のご案内",
                description: "現在表示している「そめまる」は仮のプレースホルダイラストです。正式なイラストを受領しだい差し替え予定です。"
            )
        }
    }
}

private struct InfoCardRow: View {
    let systemImage: String
    let title: String
    let description: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, alignment: .center)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

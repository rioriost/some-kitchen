# 染の台所帖（SomeKitchen）

和惣菜・弁当の調理現場向けレシピ管理・営業日メニュー計画・買い出し集計 iOS アプリ（iOS 26.0+ / Swift 6 / SwiftUI / SwiftData / 完全ローカル動作）。

## 主な機能

- **レシピ管理（レシピタブ）**: 重量基準（g/kg）・食数基準（食/人前）・個数基準（個/本/枚/パック）のレシピ登録、検索（全角半角・ひらがな/カタカナ揺らぎ吸収）・カテゴリ絞り込み・お気に入り・アーカイブ・複製、カメラ/フォトライブラリからの写真添付（長辺 2048px 以下へ自動縮小・EXIF/GPS 除去）。
- **営業日メニュー計画（メニュータブ）**: `Asia/Tokyo` 固定の営業日キー（`YYYY-MM-DD`）で日別仕込み予定を管理。日跨ぎ・タイムゾーン変更でもズレない設計。メニューセット（テンプレート）保存・呼び出しに対応。
- **買い物リスト自動集計（買い物タブ）**: 正確な `Decimal` 演算による `g↔kg` / `mL↔L` / 大さじ・小さじ合算、異種単位・定性量（適量・少々・お好みで）の分離、常備品除外・手持ち数量控除・仕入単位（袋/パック）切り上げ表示（例：`2袋（1kg）`）、仕入先別グルーピング、`ShareLink` によるテキスト共有。メニュー/レシピ変更時は差分確認付き再計算と追加不足検知に対応。
- **データ保護・バックアップ（設定）**: 全データ＋写真＋SHA-256 整合性検証を含む単一ファイル `.somekitchenbackup` の書き出し・読み込み。復元時は復元前自動セーフティバックアップ作成＋2 フェーズ原子置換でデータ破損を防止。

## 設計ドキュメント

- [docs/some-kitchen-ios-implementation-plan.md](docs/some-kitchen-ios-implementation-plan.md) — 設計仕様書（v1.1 レビュー改訂版）
- [docs/implementation-plan.md](docs/implementation-plan.md) — 実装設計書・HIG デザインコントラクト・テスト計画（T01–T17）

## ビルド・テスト環境

- Xcode 26+（検証済み環境: Xcode 27.2 / Swift 6.4.2 / iOS 27.2 SDK）
- Deployment Target: `iOS 26.0`
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`project.yml` から `SomeKitchen.xcodeproj` を生成）
- [SwiftLint](https://github.com/realm/SwiftLint)（`.swiftlint.yml`）

### Xcode プロジェクト生成

```bash
xcodegen generate
```

### 署名設定（実機ビルド・TestFlight / App Store 配布時）

Team ID や署名設定はリポジトリに含めません。サンプルファイルをコピーしてローカル設定を作成してください（`Config/LocalSigning.xcconfig` は `.gitignore` 済みです）。

```bash
cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig
# Config/LocalSigning.xcconfig を編集して DEVELOPMENT_TEAM 等を設定
```

### コマンドライン検証

> `xcode-select` が Command Line Tools を指している環境では `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` を指定してください。

```bash
# 静的解析（strict）
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  swiftlint lint --config .swiftlint.yml --strict

# ユニットテスト + UIテスト（iOS シミュレータ）
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild test \
  -project SomeKitchen.xcodeproj \
  -scheme SomeKitchen \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGNING_ALLOWED=NO

# 実機向けジェネリックビルド確認（署名なしコンパイル検証）
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild build \
  -project SomeKitchen.xcodeproj \
  -scheme SomeKitchen \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO
```

## プライバシーポリシー

本アプリは完全オフライン・ローカル保存で動作し、個人情報の収集や外部送信は一切行いません。詳細は [PRIVACY.md](PRIVACY.md) をご覧ください。

- App Store Connect 用 URL: `https://github.com/rioriost/some-kitchen/blob/main/PRIVACY.md`

## ライセンス

[MIT License](LICENSE)


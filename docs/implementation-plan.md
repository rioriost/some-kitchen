# 染の台所帖 — 実装設計・作業計画書

- 基準設計書：`docs/some-kitchen-ios-implementation-plan.md`（v1.1 レビュー改訂版）
- 作成日：2026-12-05
- 開発・検証環境：macOS（Mac Studio）/ Xcode 27.2（Build 27B52）/ Swift 6.4.2 / iOS 27.2 SDK・Simulator（iPhone 18 Pro）
- Deployment Target：iOS 26.0
- プロジェクト管理：XcodeGen（`project.yml`）＋ SwiftLint（`.swiftlint.yml`）

---

## 1. Apple HIG デザインコントラクト（iOS 26+）

| 項目 | 契約内容 | 根拠 |
|---|---|---|
| 目的と主タスク | ワンオペ店主がレシピ蓄積 → 営業日メニュー決定 → 仕入先別買い物・チェックを最短手数・片手操作で完結する | `APPLE-HIG` (`designing-for-ios`, 2026-12-05取得) |
| ナビゲーション | 標準 `TabView` 3タブ（`レシピ` `book` / `メニュー` `calendar` / `買い物` `cart`）＋各タブ独立 `NavigationStack`。タブ常時表示・ラベル必須・設定はツールバー歯車からシート/遷移 | `APPLE-HIG` (`tab-bars`, 2026-12-05取得, Update 2026-06-08) |
| Liquid Glass | 標準 `TabView`・`NavigationStack`・`ToolbarItem`・`.searchable`・`.sheet` に委ね、コンテンツ行やカードへ独自ガラス表現を重ねない | `APPLE-HIG` (`tab-bars`) |
| カラー・外観 | システム意味色（`.primary`, `.secondary`, `systemGroupedBackground` 等）を基本とし、藍色 `AccentColor` のみブランドアクセントに適用。Light / Dark / High Contrast 専用カラーセットで WCAG AA（4.5:1 / 3:1）確保 | `APPLE-HIG` (`accessibility`, 2026-12-05取得) |
| アクセシビリティ | Dynamic Type（`accessibility3` 以上でも縦積み・折返しで欠落なし）、最小タップ領域 44×44pt、チェック状態はアイコン＋取り消し線＋`accessibilityValue` 併用（色のみ不可）、そめまる装飾は `.accessibilityHidden(true)` | `APPLE-HIG` (`accessibility`), `ACCESSIBILITY` |
| 状態・誤操作防止 | 編集画面は明示的な「保存」「キャンセル」、破壊的操作（アーカイブ／削除／バックアップ全置換）は確認ダイアログ＋必要に応じて安全バックアップを提供 | `HEURISTIC`, `APPLE-HIG` |
| プライバシー・権限 | カメラ／写真ライブラリ権限は利用時のみ要求し、拒否時は写真なし続行を許可。`PrivacyInfo.xcprivacy` で非トラッキング申告。オフライン完結 | `APPLE-SDK`, `APPLE-POLICY` |
| 検証カバレッジ制約 | シミュレータ検証は iOS 27.2（iPhone 18 Pro）で実施。iOS 26.0 実機・実機カメラ・実機 VoiceOver 音声操作は別途実機検証対象として明記 | 検証ポリシー |

---

## 2. ディレクトリ構成とモジュール境界

```text
project.yml                                  # XcodeGen 定義（SomeKitchen, SomeKitchenTests, SomeKitchenUITests）
.swiftlint.yml                               # SwiftLint 設定
.gitignore                                   # Build成果物・LocalSigning.xcconfig 除外
Config/
  LocalSigning.xcconfig.example              # 開発者ローカル署名設定テンプレート（Team ID 等はgit非追跡）
SomeKitchen/
  App/
    SomeKitchenApp.swift                     # ModelContainer生成、launchArguments処理、ルート構築
    AppEnvironment.swift                     # AppDependencies（PhotoStore, BackupService, SampleSeeder, 設定）
    RootTabView.swift                        # 3タブTabView + 設定シート + タブ間遷移（メニュー→買い物）
  Domain/
    BusinessDate.swift                       # Asia/Tokyo 暦日値型（YYYY-MM-DD）・パース・曜日表示
    MeasurementUnit.swift                    # UnitGroup / MeasurementUnit / RecipeBaseUnit / AmountKind / QualitativeAmount
    QuantityFormatter.swift                  # Decimal丸め、g↔kg・mL↔L自動フォーマット、パック表記
    JapaneseNormalizer.swift                 # 全角半角・空白・カタカナ/ひらがな正規化検索
    RecipeValidation.swift                   # レシピ・材料・メニュー入力バリデーション
    ShoppingDomainModels.swift               # 純粋Swift入出力DTO（集計・再集計・差分・共有テキスト）
    ShoppingCalculator.swift                 # 集計・倍率計算・パック切り上げ・チェック状態遷移・再集計差分エンジン
    ShoppingShareFormatter.swift             # 仕入先別買い物リスト共有テキスト生成（R11）
    BackupDTO.swift                          # Codable v1 JSON DTO（Decimal文字列表現、SHA-256、UTType）
    BackupValidator.swift                    # 形式バージョン・サイズ・UUID重複・参照整合・数量・写真検証
  Data/
    Schema/
      SchemaV1.swift                         # VersionedSchema V1 全@Model（Category, Supplier, Ingredient, Recipe, RecipeIngredient, RecipeStep, MenuPlan, MenuPlanItem, MenuTemplate, ShoppingList, ShoppingItem, ShoppingContribution, PhotoAsset）
      SchemaMigration.swift                  # SchemaMigrationPlan + 永続/インメモリ/テスト用 ModelContainer ファクトリ
    Services/
      KitchenRepository.swift                # SwiftData CRUD・参照整合チェック（食材削除拒否/統合、仕入先削除時未分類化）
      ShoppingListService.swift              # SwiftData ↔ ShoppingCalculator 橋渡し・フィンガープリント検知・単一トランザクション再集計
      SampleDataSeeder.swift                 # 初回/デモ用の汎用和食サンプルデータ（実店舗レシピは含めない）
  Shared/
    Components/
      SomemaruView.swift                     # 差し替え可能なそめまるプレースホルダイラスト（空状態・About限定）
      EmptyStateView.swift                   # ContentUnavailableView 準拠の空状態ラッパー
      DecimalTextField.swift                 # 日本語キーボード・小数入力対応の数量入力コンポーネント
      UnitPicker.swift                       # 単位選択ピッカー
      ErrorAlertModifier.swift               # 日本語の原因＋回復手順エラーアラート
    PhotoStore/
      PhotoStore.swift                       # ImageIO縮小(上限2048px)・EXIF/位置情報除去・SHA-256・サムネイルキャッシュ・孤立GC
      CameraPicker.swift                     # UIImagePickerController カメララッパー（権限拒否時フォールバック対応）
    Backup/
      BackupDocument.swift                   # FileDocument + UTType(jp.nishigata.somekitchen.backup)
      AtomicBackupService.swift              # 2フェーズ・ステージング復元＋事前安全バックアップ＋全件エクスポート
  Features/
    Recipes/
      RecipeListView.swift                   # 検索（料理名・材料・カテゴリ）、更新順/名前順、アーカイブ切替
      RecipeDetailView.swift                 # 完成写真、基本量、材料、手順、メモ、複製・アーカイブ・編集
      RecipeEditorView.swift                 # 新規/編集シート、写真選択/撮影、食材候補オートコンプリート＋即時作成
      IngredientQuickPickerSheet.swift       # 食材検索・別名マッチ・新規食材作成シート
    MenuPlan/
      MenuPlanView.swift                     # 営業日切替（今日/明日/DatePicker）、料理一覧、数量調整、買い物リスト生成遷移
      RecipeSelectionSheet.swift             # 検索付き複数レシピ選択＋同日重複確認（既存行加算 or 別行追加）
      MenuPlanItemEditSheet.swift            # 目標量・単位編集（非互換単位ガード＋倍率プレビュー）
      MenuTemplateSheet.swift                # よく使うメニューセット保存・一覧・営業日への一括適用（R10）
    Shopping/
      ShoppingListView.swift                 # 仕入先別セクション、未購入件数、片手チェック、変更バナー、購入済み折りたたみ、ShareLink
      ShoppingItemRow.swift                  # 44pt以上タップ領域、数量/パック表示、追加不足/要確認バッジ、スワイプ操作
      ShoppingItemDetailSheet.swift          # 手持ち数量・購入数量上書き・仕入先変更・常備品スキップ・レシピ別内訳表示
      ManualShoppingItemSheet.swift          # レシピ外品目（容器・洗剤等）手動追加
      RecalcDiffSheet.swift                  # 再集計差分プレビュー（追加/増減/削除/要確認）と適用確認
    Settings/
      SettingsView.swift                     # マスター管理遷移、常備品既定設定、バックアップ/復元、サンプル読込、アプリ情報
      IngredientMasterView.swift             # 食材一覧・編集（別名・既定単位・仕入先・購入パック・常備品）・統合削除
      CategorySupplierMasterView.swift       # カテゴリ・仕入先管理（並べ替え・追加・名称変更・削除時未分類化）
      BackupRestoreView.swift                # 書き出し（営業秘密注意表示）・読み込みプレビュー・全置換確認・最終日時表示
      AboutView.swift                        # バージョン、データ管理説明、そめまる、オフライン動作ポリシー
  Resources/
    Assets.xcassets/                         # AccentColor（藍色 Light/Dark/HighContrast）、AppIcon
    Info.plist                               # NSCameraUsageDescription, NSPhotoLibraryUsageDescription, UTExportedTypeDeclarations
    PrivacyInfo.xcprivacy                    # Privacy Manifest
SomeKitchenTests/
  DomainTests/                               # T03, T04, T05, T06, T07, T09, T13(Validator), T17, 境界値パラメータ化テスト
  PhotoStoreTests/                           # ImageIO縮小・EXIF除去・チェックサム・孤立回収・エラー処理
  DataPersistenceTests/                      # T01, T02, T08, T10, T14(旧スキーマ移行シミュレーション含む一時ディスクストア)
  BackupRestoreTests/                        # T12, T13(破損JSON/参照不整合/未来バージョン/サイズ超過/ロールバック検証)
SomeKitchenUITests/
  SomeKitchenUITests.swift                   # T01, T08, T11, T15(Dynamic Type/Dark Mode), 主要導線E2E
```

---

## 3. 主要設計判断とアルゴリズム詳細

### 3.1 単位系と互換性（`MeasurementUnit`）
- **重量グループ（`.weight`）**：基準 `g`。`g (×1)`、`kg (×1000)`。
- **体積グループ（`.volume`）**：基準 `mL`。`mL (×1)`、`L (×1000)`、`tbsp / 大さじ (×15)`、`tsp / 小さじ (×5)`。
- **個数グループ（`.count(CountUnit)`）**：`piece(個)`, `stick(本)`, `sheet(枚)`, `bag(袋)`, `bunch(束)`, `pack(パック)`, `can(缶)`, `block(丁)`, `slice(切れ)`, `cupGo(合)`, `serving(食)`。各個数単位は独立した互換グループであり、異なる個数単位間・重量と体積間は合算しない（T04）。
- **数値なし（`.qualitative`）**：`適量`, `少々`, `お好みで`。数値合算から除外し、集約キー `"qualitative:\(ingredientID):\(qualitative.rawValue)"`（食材ごとにまとめつつ詳細にレシピ別メモを保持）で買い物確認項目を生成する。
- **料理の基本単位（`RecipeBaseUnit`）**：重量（`g`, `kg`）、食数（`serving / 食`）、個数（`piece / 個`, `stick / 本`, `sheet / 枚`, `pack / パック` 等）。基本単位と目標単位が同じ互換グループに属する場合のみ `multiplier = targetInBase / recipeBaseInBase` を計算し、非互換時は `CalculationError.incompatibleBaseUnit` で拒否する。

### 3.2 買い物リスト計算・購入済みチェック・再集計ルール
1. **必要量・不足・パック切り上げ**：
   - `required = Σ (ingredientQtyInBase * (targetInBase / recipeBaseInBase))`（すべて `Decimal` 演算、丸めは表示時のみ）
   - `shortage = excludedAsStaple ? 0 : max(0, required - onHand)`
   - `remaining = max(0, shortage - purchasedQuantity)`
   - パック切り上げ：`packQuantity > 0` かつ `packUnit` が項目単位と互換の場合、`packSizeBase = convertToBase(packQuantity, packUnit)`、`packCount = ceil(remaining / packSizeBase)`、`plannedPurchase = packCount * packSizeBase`（`remaining == 0` なら `0`）。
   - `purchaseOverride` が設定されている場合：`effectivePlannedPurchase = purchaseOverride`、かつ `purchaseOverride < remaining` のとき `needsReview = true`。
2. **購入済みチェックと取消**：
   - チェック ON：`increment = effectivePlannedPurchase`（定性項目は 0）、`lastCheckedIncrement = increment`、`purchasedQuantity += increment`、`checked = true`。
   - チェック OFF：`purchasedQuantity = max(0, purchasedQuantity - lastCheckedIncrement)`、`lastCheckedIncrement = 0`、`checked = false`。
3. **再集計（`ShoppingCalculator.recalculate`）**：
   - 既存リスト項目と新集計項目を `aggregationKey` で突合し、差分（`added`, `increased`, `decreased`, `removed`, `needsReview`）を算出。
   - 適用時は既存項目の `onHandQuantity`, `purchasedQuantity`, `supplierID`（手動変更維持）, `excludedAsStaple`, `purchaseOverride`, `notes` を引き継ぐ。
   - `remaining > 0` となった既チェック項目は自動で `checked = false`, `lastCheckedIncrement = 0` に戻し、追加購入が必要であることを明示する（T09）。
   - 手動追加項目（`.manual`）はそのまま保持。新メニューから消えた既購入項目（`purchasedQuantity > 0`）は `.retainedPurchased` として履歴保持する。

### 3.3 SwiftData スキーマとマイグレーション方針（T14）
- 初版から `SomeKitchenSchemaV1: VersionedSchema`（`versionIdentifier = Schema.Version(1, 0, 0)`）と `SomeKitchenMigrationPlan: SchemaMigrationPlan` を定義。
- 将来の CloudKit 同期を見据え、全エンティティに安定した `id: UUID` を持たせ、関係には明示的な `@Relationship(deleteRule:inverse:)` を設定。
- T14 検証用として、テストターゲット内に一時ディスク上の旧スキーマ（例：V1 前提の初期スキーマ）→ 現行スキーマ移行テスト（軽量マイグレーションによる実ファイル再オープン＋データ保全検証）を組み込む。

### 3.4 バックアップ・復元（2フェーズ・ステージング）
- 独自 UTType：`jp.nishigata.somekitchen.backup`（拡張子 `.somekitchenbackup`, `public.json` 準拠）。
- 制限値：ファイル全体最大 100MB、個別写真デコード後最大 15MB、`formatVersion == 1`。
- 復元手順：
  1. ファイルサイズ検査 → JSON デコード → `BackupValidator.validate`（バージョン・UUID重複・参照整合・正数・単位・SHA-256）。
  2. 写真を一時ステージングディレクトリへ展開し、デコード可能画像かつ SHA-256 一致を検証。
  3. 現行データの安全バックアップを `Application Support/SomeKitchen/PreRestoreBackups/` へ書き出し。
  4. `ModelContext`（`autosaveEnabled = false`）内で全モデル置換 → `try context.save()`。失敗時は `context.rollback()` かつステージング削除。
  5. 保存成功後に本番写真ディレクトリへステージング写真を反映し、不要旧写真をクリーンアップ。

---

## 4. サブエージェント並列実装計画

ファイル競合ゼロで高速実装するため、以下の Wave 構成で並列実行する：

| Wave | 実行担当 | 対象ディレクトリ（排他所有） | 完了基準 |
|---|---|---|---|
| Wave 1 | 親エージェント | `docs/`, `project.yml`, `.swiftlint.yml`, `.gitignore`, `Config/`, `Resources/` | プロジェクト定義・リソース完備 |
| Wave 2（並列×2） | Subagent A / Subagent B | **A**: `SomeKitchen/Domain/**` + `SomeKitchenTests/DomainTests/**`<br>**B**: `SomeKitchen/Shared/PhotoStore/**`, `SomeKitchen/Shared/Components/**` + `SomeKitchenTests/PhotoStoreTests/**` | 純粋Swiftドメイン・計算・バリデータ・写真ストア・共通UI部品完備 |
| Wave 3（Schema定義後 並列×2） | 親（SchemaV1定義）→ Subagent C / Subagent D | **C**: `SomeKitchen/Data/Services/**` + `SomeKitchenTests/DataPersistenceTests/**`<br>**D**: `SomeKitchen/Shared/Backup/**` + `SomeKitchenTests/BackupRestoreTests/**` | SwiftData永続化・再集計サービス・2フェーズバックアップ復元完備 |
| Wave 4（並列×4） | Subagent E / F / G / H | **E**: `SomeKitchen/Features/Recipes/**`<br>**F**: `SomeKitchen/Features/MenuPlan/**`<br>**G**: `SomeKitchen/Features/Shopping/**`<br>**H**: `SomeKitchen/Features/Settings/**` | 全4機能領域の SwiftUI 画面・HIG準拠実装完備 |
| Wave 5 | 親エージェント | `SomeKitchen/App/**`, `SomeKitchenUITests/**`, 結合ビルド・検証 | `xcodegen`, `swiftlint`, `xcodebuild test`（Unit+UI）全合格、シミュレータ画面実写確認（Light/Dark/Dynamic Type） |

---

## 5. 受入テスト対応マトリクス（T01〜T17）

| テストID | 検証方法 | 担当テストスイート |
|---|---|---|
| T01 レシピ登録永続化 | 一時ディスク ModelContainer 再オープン + XCUITest | `DataPersistenceTests`, `SomeKitchenUITests` |
| T02 基本量の違い | 重量(1kg)・食数(10食)・個数(5本)の同一営業日登録・集計 | `DataPersistenceTests`, `DomainTests` |
| T03 互換単位合算 | 400g + 0.6kg = 1kg（表示・計算） | `DomainTests` |
| T04 非互換単位非合算 | 同一食材 g と mL が別行保持 | `DomainTests` |
| T05 倍率計算 | 1kg→2.5kg の正確な Decimal 2.5倍 | `DomainTests` |
| T06 簡易在庫差し引き | 必要1kg−手持ち300g=700g、過剰在庫時0 | `DomainTests` |
| T07 パック切り上げ | 不足700g/500g=2袋、1000g/500g=2袋、境界値 | `DomainTests` |
| T08 購入状態永続化 | チェック・手動追加品・再起動後保持 | `DataPersistenceTests`, `SomeKitchenUITests` |
| T09 再集計追加不足 | 購入後メニュー増加でチェック自動解除＋追加不足表示 | `DomainTests`, `DataPersistenceTests` |
| T10 仕入先別分類 | 仕入先グルーピング＋未分類セクション | `DomainTests`, `DataPersistenceTests` |
| T11 オフライン完結 | ネットワーク依存ゼロ設計 + XCUITest 一気通貫 | `SomeKitchenUITests` |
| T12 バックアップ復元一致 | 全エンティティ・写真・ID・チェック状態ラウンドトリップ | `BackupRestoreTests` |
| T13 不正ファイル耐性 | 破損JSON・参照不整合・未来バージョン・改ざん写真で既存データ無傷 | `DomainTests`, `BackupRestoreTests` |
| T14 スキーマ移行 | 旧スキーマ（V0→V1）一時ディスクストア移行とデータ保持 | `DataPersistenceTests` |
| T15 アクセシビリティ/外観 | Dark Mode・Dynamic Type 最大付近・AXラベル/値・シミュレータ実写確認 | `SomeKitchenUITests` + 実機/シミュレータ画面検証 |
| T16 権限拒否耐性 | 写真/カメラ未許可時のレシピ登録・フォールバック導線 | `PhotoStoreTests`, `SomeKitchenUITests` |
| T17 営業日タイムゾーン耐性 | `BusinessDate` Asia/Tokyo 暦日キーが端末TZ変更で不変 | `DomainTests`, `DataPersistenceTests` |

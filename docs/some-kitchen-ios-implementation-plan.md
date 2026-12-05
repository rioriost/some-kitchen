# 染の台所帖 — iOS アプリ実装計画

- 文書種別：実装計画・MVP仕様（レビュー改訂版 v1.1）
- 作成日：2026-12-05（改訂日：2026-12-05）
- 対象：iPhone / iOS 26.0 以降（開発・検証環境：Xcode 27.2 / Swift 6.4.2 / iOS 27.2 SDK・シミュレータ）
- 対象店舗：にしがた食堂 染（ワンオペ運営）
- 開発方式：Swift / SwiftUI によるネイティブアプリ

> **改訂サマリー（v1.0 → v1.1 レビュー反映）**
> 1. 開発・検証環境（Xcode 27.2 / Swift 6.4.2 / iOS 27.2 SDK）と iOS 26.0 実機検証のカバレッジ境界を明記。
> 2. 数値なし分量（「適量」「少々」等）のモデル表現、営業日の暦日キー（`YYYY-MM-DD`）、および `Decimal` 固定小数点集計と表示単位の自動正規化ルール（g↔kg, mL↔L）を具体化。
> 3. 再集計時の購入済みチェック・取消・追加不足・購入数量上書き（`needsReview`）・常備品除外フラグの厳密な状態遷移を定義。
> 4. SwiftData の 2 フェーズ・ステージング復元と事前安全バックアップ、独自 UTType（`.somekitchenbackup`）とサイズ・SHA-256 検証上限を明文化。
> 5. Apple HIG（iOS 26/27 TabView・Liquid Glass・AccentColor コントラスト・Accessibility・PrivacyInfo.xcprivacy）および Keychain 署名構成の運用ルールを補完。
> 6. MVP 実装に R10（購入単位切り上げ＋よく使うメニューセット）と R11（`ShareLink` テキスト共有）を取り込み、実店舗試用前のプロトタイプ検証を前進。

## 1. 目的と前提

「染の台所帖」は、店主がレシピを蓄積し、営業日に作る料理を選び、必要な食材をまとめて買い物できるようにする個人専用の厨房アシスタントである。

**Kitchen First, Management Second.** 管理のための入力を増やすのではなく、買い忘れ、重複購入、手書きの転記、レシピを探す時間を減らす。

### 1.1 要件の由来

| 区分 | 内容 |
|---|---|
| 明示された要件 | iOS 26以上、Apple HIGに沿ったシンプルなUI、小規模・ワンオペ店舗、仕入れ・買い物リストを重視 |
| 元の設計案から継承 | 写真付きレシピ、料理ごとの重量・食数・個数、複数レシピの材料合算、仕入先別分類、そめまる、バックアップ・復元 |
| 本計画で提案 | ネイティブアプリ、3タブ、ローカルファースト、SwiftData、買い物時だけの簡易在庫確認、購入単位への切り上げ、手動品目、段階的なiCloud同期 |
| 優先度を下げる | 詳細な分量シミュレーション、原価計算、製造記録、歩留まり、価格履歴、改訂履歴 |

元の設計案はPWAとNetlifyを想定していた。本計画ではiOS専用という条件を踏まえ、ネイティブSwiftUIへ変更する。iPhoneのみで利用する店主とは別に、開発・署名・配布を担当する開発者のMac/Xcode環境が必要となる。

### 1.2 Build vs. Buy の判定

本格導入前に Paprika、だんどりレシピ等で、実店舗のレシピ5〜10件を使って以下の受入シナリオと比較検証する余地を残しつつ、本リポジトリでは「ワンオペ店舗向けの仕入先別合算・購入パック切り上げ・買い物時のみの簡易在庫差し引き・オフライン完結＋完全バックアップ」という固有要件を実動作で検証するため、MVPプロトタイプの独自開発を進める（Phase 5 の実店舗試用で既存アプリとの比較・最終採否を確認する）。既存製品の機能不足は実機検証なしに断定しない。

## 2. スコープ

| ID | 要件 | 優先度 |
|---|---|---|
| R01 | レシピの登録・編集・複製・検索・アーカイブ | Must |
| R02 | 完成写真、材料、分量、調理手順、メモ | Must |
| R03 | 重量・食数・個数から基本量を選択 | Must |
| R04 | 日付別に作る料理を選択し、必要なら仕込み量を変更 | Must |
| R05 | 複数料理の食材を同一食材・互換単位ごとに自動集計 | Must |
| R06 | 買い物時の手動品目追加、購入済みチェック、数量修正 | Must |
| R07 | 仕入先別の買い物リスト表示 | Must（提案） |
| R08 | 手持ち食材を除外または必要量から差し引く | Must（提案） |
| R09 | オフライン操作、端末内永続化、バックアップ・復元 | Must（提案） |
| R10 | よく使うメニューセット、購入単位への切り上げ | Should |
| R11 | 買い物リスト共有、簡易改良メモ | Should |
| R12 | iCloud同期、簡易原価計算 | Could |
| R13 | 詳細製造記録、歩留まり、仕入価格履歴、スタッフ・複数店舗管理 | MVP対象外 |

Must は開発上の提案を含み、店主の確認をもって確定する。R04 の数量変更は買い物集計に必要な最小限の倍率指定であり、専用の複雑な換算画面は設けない。

## 3. 日常業務フロー

```mermaid
flowchart TD
    A[レシピを登録] --> B[営業日を選択]
    B --> C[作る料理を選択]
    C --> D[必要な食材を自動合算]
    D --> E[手持ち食材を確認]
    E --> F[仕入先別の買い物リスト]
    F --> G[購入済みをチェック]
    G --> H[厨房でレシピを参照]
    H --> I[必要に応じてレシピを更新]
    I --> A
```

基本量のまま作る場合は数量入力を要求しない。材料マスターの事前作成も強制せず、レシピ入力時に必要な食材を作成できるようにする。

## 4. UI / UX 設計

### 4.1 ナビゲーション

標準 `TabView` と各タブの `NavigationStack` を使用する。タブは常時表示し、アイコンだけでなくラベルを付ける。設定はツールバーから遷移し、常設タブにはしない。

| タブ | SF Symbols | 主な操作 |
|---|---|---|
| レシピ | `book`（iOS標準Tabで選択時filled適応） | 検索、新規登録、閲覧、編集 |
| メニュー | `calendar` | 営業日の選択、料理の追加、数量調整、メニューセット適用 |
| 買い物 | `cart` | 食材集計、在庫確認、仕入先別表示、購入済みチェック、共有 |

```mermaid
flowchart LR
    T[TabView] --> R[レシピ一覧]
    T --> M[営業日メニュー]
    T --> S[買い物リスト]
    R --> RD[レシピ詳細]
    RD --> RE[編集]
    R --> RE
    M --> P[レシピ選択シート]
    M --> S
    S --> V[在庫・購入数量確認]
    S --> A[品目追加シート]
    T --> SE[設定・バックアップ]
    SE --> IM[食材・仕入先管理]
```

### 4.2 Apple HIG / iOS 26

- `List`、`Form`、`Section`、`Button`、`Toggle`、`DatePicker`、`searchable`、`ToolbarItem`、標準シートなどを優先する。
- Liquid Glass は標準ナビゲーション・ツールバー等に任せる。コンテンツカードすべてにガラス効果を重ねない。独自タブバーや独自戻るボタンは原則作らない。
- システムの文字スタイルと色を利用し、ライト・ダークモード、Dynamic Type、VoiceOver、コントラスト強調、透明度低減、視差効果低減に対応する。
- タップ領域は原則44×44pt以上を確保する。チェック状態は色の違いだけで示さず、チェックマークとアクセシビリティ値を併用する。
- 画面をまたいで保存状態を曖昧にしない。編集画面では「保存」「キャンセル」、破壊的操作では確認または取り消しを提供する。
- 料理写真と店主のコンテンツを主役にし、ブランド色は控えめな藍色をアクセント（`AccentColor`）として使う。ライト・ダーク・コントラスト強調の各外観で WCAG AA（通常テキスト 4.5:1 以上、大テキスト・ボールド 3:1 以上）を満たす専用カラーセットを用意し、本文や背景の可読性を損なわない。
- そめまるはアプリアイコン、空状態、初回案内、アプリ情報画面などに限定する。購入リストやレシピ手順の閲覧を邪魔しない。正式イラスト受領前は差し替え可能なプレースホルダ描画コンポーネントを用い、装飾画像には `.accessibilityHidden(true)` を設定する。
- 買い物中は片手でチェックできる行全体のタップ領域、大きな品名・数量、短い操作経路を優先する。
- iPhoneの各画面サイズ・文字サイズで確認する。横向き・iPad専用最適化はMVP外だが、標準レイアウトを使い画面崩れを防ぐ。

### 4.3 画面仕様

#### レシピ一覧

- 料理名、サムネイル、カテゴリ、基本量を表示。
- 料理名・材料名・カテゴリで検索。初期表示は最近更新順、任意で名前順。
- `+` で追加。削除よりアーカイブを優先。

#### レシピ詳細・編集

- 完成写真、基本量、材料一覧、手順、自由メモ。
- 食材名の入力時に既存食材を候補表示し、必要なら新規作成する。
- 写真・手順は任意。料理名と正の基本量を必須とする。材料ゼロの下書きも保存可とするが、買い物生成時に警告する。
- 料理を作る際に閲覧しやすい縦スクロール。編集は別画面またはシートで行う。

#### 営業日メニュー

- 初期表示は今日。明日や任意の日付に切り替え可能。
- 検索付きの料理選択シートで複数レシピを追加。
- 基本量のまま追加し、必要な場合だけ数量を変更する。
- 同日のレシピ追加は既存行の数量を増やすか、ユーザーが確認して別行にする。
- 「買い物リストを作成」で集計結果へ遷移する。

#### 買い物リスト

- 日付、未購入件数、仕入先別セクションを表示する。
- 品名、購入必要量、購入済み状態を表示。詳細で使用料理と内訳を確認できる。
- スワイプまたは明示ボタンで数量修正、手持ちあり、仕入先変更を行う。
- 容器、洗剤等のレシピにない品目も手動追加できる。
- 購入済みは折りたたみ可能。誤チェックは再タップで戻せる。
- メニュー変更時は差分を表示し、確認後に再集計する。既購入品や手動品目を勝手に消さない。
- `ShareLink` 等でテキスト共有（Should）。

#### 設定

- 食材・カテゴリ・仕入先の編集。
- バックアップ作成、復元、最終バックアップ日時。
- アプリバージョン、データ管理についての説明。

## 5. 技術アーキテクチャ

| 項目 | 採用方針 |
|---|---|
| 言語 / UI | Swift 6言語モード / SwiftUI |
| Deployment Target | iOS 26.0 |
| ビルド | Xcode 27.2（Build 27B52）/ Swift 6.4.2 / iOS 27.2 SDK。XcodeGen (`project.yml`) でプロジェクトを再現可能に生成。シミュレータ検証は iOS 27.2 で実施し、iOS 26.0 実機・旧ランタイム検証はカバレッジ制約として明記 |
| 永続化 | SwiftData (`ModelContainer`, `ModelContext`, `@Model`, `@Query`, `VersionedSchema`, `SchemaMigrationPlan`) |
| 状態管理 | SwiftUI標準状態、必要に応じて `@Observable` |
| 写真 | PhotosUI `PhotosPicker`、カメラはシステムUIをラップ、ImageIOで縮小 |
| 検索 | SwiftDataの取得と日本語の正規化検索。規模に応じて最適化 |
| バックアップ | Codable DTO + バージョン付きJSON + 写真、システムファイル入出力 |
| 同期 | MVPはローカルのみ。CloudKitは別フェーズで検証 |
| テスト | Swift Testing、XCTest / XCUITest |
| 外部依存 | 原則なし。必要性が明確なもののみ採用 |

```mermaid
flowchart TD
    UI[SwiftUI Views] --> VM[Feature State / Observable]
    VM --> UC[Use Cases]
    UC --> CALC[純粋Swift 集計・単位変換]
    UC --> REPO[Persistence Adapter]
    REPO --> SD[SwiftData]
    UC --> PHOTO[Photo Store]
    PHOTO --> FS[Application Support]
    UC --> BK[Backup / Restore]
    BK --> FILE[Files / iCloud Driveへの手動書き出し]
```

少人数開発のため、巨大なClean Architectureや汎用DIコンテナは導入しない。買い物計算と単位変換はUIやSwiftDataに依存しない純粋なSwiftとして分離する。永続化操作は適切なアクター境界を設け、写真の縮小・バックアップ生成などの重い処理をUIスレッドで実行しない。

### 5.1 推奨ディレクトリ構成

```text
SomeKitchen/
  App/                    # App entry / dependencies / navigation
  Domain/                 # Value types, units, calculation, validation
  Data/                   # SwiftData models, schema, repositories
  Features/
    Recipes/
    MenuPlan/
    Shopping/
    Settings/
  Shared/
    Components/
    PhotoStore/
    Backup/
  Resources/              # Assets, localizations, sample fixtures
SomeKitchenTests/
SomeKitchenUITests/
```

## 6. データモデル

### 6.1 エンティティ

全エンティティにアプリ独自の安定したUUIDを持たせる。更新日時、削除方針、参照整合性を明示する。数量は `Decimal` または固定小数点相当の保存表現を使い、バイナリ浮動小数点の誤差による購入数の切り上げ誤りを防ぐ。

| モデル | 主な属性 |
|---|---|
| Recipe | id, name, categoryID?, baseQuantity (`Decimal`), baseUnitRaw, notes, photoID?, createdAt, updatedAt, archivedAt? |
| RecipeIngredient | id, recipeID, ingredientID, amountKindRaw (`quantified` / `qualitative`), quantity (`Decimal?`), unitRaw, qualitativeRaw?, note, sortOrder, optional |
| RecipeStep | id, recipeID, text, sortOrder |
| Category | id, name, sortOrder |
| Ingredient | id, name, aliases (`[String]`), defaultUnitRaw, defaultSupplierID?, purchasePackQuantity (`Decimal?`), purchasePackUnitRaw?, isStaple |
| Supplier | id, name, sortOrder |
| MenuPlan | id, businessDateKey (`"YYYY-MM-DD"`, Asia/Tokyo 暦日), createdAt, updatedAt |
| MenuPlanItem | id, menuPlanID, recipeID?, recipeNameSnapshot, targetQuantity (`Decimal`), targetUnitRaw, sortOrder |
| MenuTemplate | id, name, items (`[(recipeID, targetQuantity, targetUnitRaw)]`), createdAt, updatedAt |
| ShoppingList | id, menuPlanID, businessDateKey, generatedAt, sourceFingerprint, defaultExcludeStaples, statusRaw |
| ShoppingItem | id, listID, aggregationKey?, ingredientID?, nameSnapshot, amountKindRaw, baseUnitRaw, displayUnitRaw, qualitativeRaw?, requiredQuantity (`Decimal`), onHandQuantity (`Decimal`), purchasedQuantity (`Decimal`), lastCheckedIncrement (`Decimal`), purchaseOverride (`Decimal?`), packQuantitySnapshot (`Decimal?`), packUnitRawSnapshot?, supplierID?, checked, excludedAsStaple, needsReview, sourceKindRaw (`recipe` / `manual` / `retainedPurchased`), notes, sortOrder |
| ShoppingContribution | id, shoppingItemID, menuPlanItemID, recipeNameSnapshot, originalQuantity (`Decimal?`), originalUnitRaw, normalizedQuantity (`Decimal?`), normalizedUnitRaw, qualitativeRaw? |
| PhotoAsset | id, relativePath, mediaType, byteCount, checksumSHA256, createdAt |

```mermaid
erDiagram
    CATEGORY o|--o{ RECIPE : classifies
    RECIPE ||--o{ RECIPE_INGREDIENT : contains
    RECIPE ||--o{ RECIPE_STEP : contains
    INGREDIENT ||--o{ RECIPE_INGREDIENT : referenced_by
    SUPPLIER o|--o{ INGREDIENT : default_supplier
    PHOTO_ASSET o|--o| RECIPE : cover
    MENU_PLAN ||--o{ MENU_PLAN_ITEM : contains
    RECIPE o|--o{ MENU_PLAN_ITEM : selected
    MENU_PLAN ||--o| SHOPPING_LIST : generates
    SHOPPING_LIST ||--o{ SHOPPING_ITEM : contains
    INGREDIENT o|--o{ SHOPPING_ITEM : source
    SHOPPING_ITEM ||--o{ SHOPPING_CONTRIBUTION : derived_from
    MENU_PLAN_ITEM ||--o{ SHOPPING_CONTRIBUTION : contributes
```

SwiftDataでは実際の `@Relationship` と逆関係、削除規則を定義する。上記ID表現は論理モデルであり、同じ参照をIDとオブジェクトで二重管理する必要はない。Recipe削除は原則アーカイブ。既存の買い物履歴は名称・数量スナップショットで保持する。仕入先削除時は未分類に戻し、食材削除は参照中なら拒否または明示的な統合を案内する。

営業日はタイムスタンプではなく店舗の暦日（日本ではAsia/Tokyo）のISO日付キー `"YYYY-MM-DD"`（値型 `BusinessDate(year:month:day:)`）として保存し、端末タイムゾーン変更で日付がずれないようにする。SwiftDataの `#Predicate` で互換性問題が出やすい `enum` や複雑な集約条件は文字列 `rawValue` と純粋Swift側のドメイン計算で安全に処理する。

### 6.2 食材の同一性と単位

- 同一性は表示名でなく `Ingredient.id` で判定する。別名は候補表示に使用するが、自動統合しない。
- 日本語の全角・半角、空白、ひらがな/カタカナ（検索用途）は正規化する。にんじんと人参のような漢字表記ゆれは別名として登録可能。
- 重量は `g`、体積は `mL` を内部の基準とする。`kg`→`g`（×1000）、`L`→`mL`（×1000）、大さじ→`15mL`、小さじ→`5mL`（日本の計量スプーン規格）の換算を正確に実施する。`g` と `mL` 間は密度を推測して換算しない。
- 個、本、枚、袋、束、パック、缶、丁、切れ、合等は互いに異なる個数単位として扱い、食材固有の明示的な換算がない限り合算しない。
- 「適量」「少々」「お好みで」は `amountKind = .qualitative` の別バケットとして扱い、数値の合算から除外して買い物確認時に個別項目（使用レシピ内訳付き）として表示する。
- 表示用フォーマット規則：重量は `1000g` 以上で `kg` 表示（例：`1kg`、`1.25kg`、末尾ゼロ省略）、未満は `g` 表示。体積は `1000mL` 以上で `L` 表示、未満は `mL` 表示。内訳表示では元レシピの表記（例：`大さじ2（30mL）`）を保持する。
- 料理の基本単位は重量（g/kg）、食数（食/人前）、個数（個/本/枚 等）から選べる。基本量と目標量の単位が互換でない場合は換算を拒否する。

## 7. 買い物リスト生成アルゴリズム

### 7.1 集計

1. 営業日の各メニューについて、目標量と基本量を同じ単位に変換する。
2. `倍率 = 目標量 / 基本量` を計算する。基本量・目標量は正の値に限定する。
3. 各材料の必要量に倍率を掛け、互換単位を基準単位に正規化する。
4. `(ingredientID, 単位グループ)` ごとに集計し、使用レシピ別の内訳を保持する。
5. 買い物時に入力した手持ち数量を差し引く。常備品の除外は設定または明示操作に基づく。無条件に除外しない。
6. 購入パックサイズが設定されていれば、購入時の数量に限って切り上げる。
7. 仕入先でグルーピングし、仕入先不明の品目は「未分類」へ。
8. 購入チェック・手動追加・修正値とともに保存する。

計算は表示用丸めと分離する。丸めた表示値を再計算の入力にしない。

```text
required = sum(convertToBase(ingredientQuantity) * target / recipeBase)
shortage = max(0, required - onHand)
remaining = max(0, shortage - purchasedQuantity)
packCount = ceil(remaining / packSize)  # packSize が正で単位互換の場合のみ
purchaseQuantity = packCount * packSize
```

例：ひじき煮に人参400g、根菜煮に600g。手持ち300g、500g入りで購入する場合、必要量1kg、不足700g、購入2袋（1kg）を表示する。実際の例示値であり、店舗の実レシピではない。

### 7.2 再集計と購入済みの扱い

- 生成時点のメニュー（料理ID・目標量・単位）・材料明細（食材ID・分量種別・数量・単位・任意フラグ）・仕入先・購入パック設定を正規化ソートして SHA-256 フィンガープリントを生成し、変更を検知する。
- 生成済みリストは自動的に置き換えず、変更バナーと差分確認シート（追加・増減・削除・要確認項目）を提示し、店主の確認後に再集計を適用する。
- 同一集約キー（`ingredientID + unitGroup` または `ingredientID + qualitative`）で既購入数量・手持ち数量・仕入先変更・常備品除外・購入数量上書きを引き継ぐ。上書き値（`purchaseOverride`）が新たな不足残量（`remaining`）を下回る場合は `needsReview = true` として警告バッジを表示する。
- 購入済みチェック操作の厳密ルール：
  - チェック ON 時：その時点の購入予定数量（`plannedPurchaseQuantity`）を `lastCheckedIncrement` に記録し、`purchasedQuantity += lastCheckedIncrement`、`checked = true` とする。
  - 誤チェック取消（チェック OFF）時：`purchasedQuantity = max(0, purchasedQuantity - lastCheckedIncrement)`、`lastCheckedIncrement = 0`、`checked = false` に戻す。
  - 再集計で不足が増加（`remaining = max(0, shortage - purchasedQuantity) > 0`）した場合：自動的に `checked = false`、`lastCheckedIncrement = 0` に戻し、既購入分と追加不足分の両方（例：「購入済 1kg / 追加必要 500g（1袋）」）を明示表示して不足が隠れないようにする。
- 手動追加品（`sourceKind == .manual`）は再集計で失われない。集計対象から消えた既購入品（`purchasedQuantity > 0`）は `sourceKind = .retainedPurchased` として履歴を残す。
- 再集計の結果と関連行は単一の `ModelContext` トランザクション（`autosaveEnabled = false` + 失敗時 `rollback()`）で一貫性を保って保存し、途中の保存失敗では変更前の状態を維持する。

### 7.3 在庫の方針

買い物リストごとに現物を確認するだけとする。毎日の入庫・出庫・棚卸しや自動在庫減算は行わない。購入済みの数量を次の日の在庫と自動的に見なさない。

## 8. 永続化・写真・バックアップ

### 8.1 ローカルファースト

- SwiftDataの永続ストアをアプリのサンドボックスに保存する。主要操作にネットワークもログインも不要。
- 初版から `VersionedSchema` と `SchemaMigrationPlan` を整備し、アプリ更新による既存データ消失を防ぐ。
- 写真は選択・撮影後にアプリ内へコピーし、ImageIOで適切な解像度に縮小する（初期上限長辺2048pxを目安、実機で調整）。サムネイルは再生成可能なキャッシュにする。
- 元の写真ライブラリのアセットIDだけに依存しない。位置情報など不要なメタデータを除去する。写真書き込みとメタデータ保存の失敗時は孤立ファイルを回収する。
- カメラ使用時のみ権限を要求する。拒否時は既存写真の選択または写真なしで続行可能にする。

### 8.2 バックアップ形式

SwiftDataの内部DBファイルをコピーするのではなく、アプリ独自の論理データ形式を定義する。初版は独自UTType（`jp.nishigata.somekitchen.backup`、拡張子 `.somekitchenbackup`、`public.json` 準拠）に対応する単一のJSONファイルとし、写真はBase64および SHA-256 チェックサム付きで含める。上限はバックアップ全体 100MB、単一写真 15MB（デコード後）とする。大規模データで問題になる場合は後続のバージョン付きアーカイブ形式へ移行する。

```json
{
  "formatVersion": 1,
  "exportedAt": "2026-12-05T01:00:00Z",
  "appVersion": "1.0.0",
  "data": {
    "categories": [],
    "suppliers": [],
    "ingredients": [],
    "recipes": [],
    "menuPlans": [],
    "menuTemplates": [],
    "shoppingLists": [],
    "photos": []
  }
}
```

例は概略であり、実装では材料明細、手順、買い物明細・内訳、設定、写真チェックサム等も含める。`Decimal` 数量は誤差のない文字列表現（例：`"400"`, `"1.25"`）でシリアライズし、IDと数量を完全に復元できる形式とする。

- `fileExporter` / `fileImporter` で「ファイル」アプリやiCloud Driveに書き出し・読み込みできるようにする。
- 復元前に形式バージョン、ファイルサイズ上限、UUID重複、参照整合性、正数制約、有効単位、写真フォーマット・SHA-256チェックサムを一括検証する。将来形式は対応するアプリバージョンを案内する。
- MVPの復元は全置換のみ。件数と対象データをプレビュー表示し、明示確認する。復元開始前に現行データの自動安全バックアップを `Application Support/PreRestoreBackups/` へ生成する。
- 2フェーズ・ステージング復元：
  1. 一時ステージング領域で DTO 検証と写真ファイルのデコード・書き込み・チェックサム再照合を完了させる。
  2. `autosaveEnabled = false` の `ModelContext` 内で既存レコード削除と復元レコード投入を行い、`try context.save()` に成功した時点でステージング写真を本番領域へ切り替える。失敗時は `context.rollback()` とステージング破棄を行い、既存データおよび既存写真を一切破壊しない。
- 初版から全件書き出し・復元試験を行う。最後のバックアップ日時を表示し、定期的に書き出すよう案内する。
- バックアップはアプリのサンドボックス外にも保存する。アンインストール、紛失、故障からの復旧を可能にするためである。
- 書き出しファイルには営業秘密が含まれる旨を表示する。MVPのJSONは暗号化されない。保存先の保護を促し、必要に応じ暗号化エクスポートを将来追加する。

### 8.3 iCloud同期（追加フェーズ）

SwiftData + CloudKitのプライベートデータベースを候補とする。MVPでは必須にしない。iCloud同期はバックアップとは別の機能であり、誤削除も同期され得る。

CloudKit対応のスキーマ制約（例：一意性制約、必須属性のデフォルト、関係のオプショナル性）と同期競合を事前検証する。アプリ側のUUIDや重複処理を用意し、写真ファイルの同期はSwiftDataレコードの同期と別に設計する。現状のローカル写真パスがCloudKitによって同期されるだけでは他端末で写真を閲覧できない。

## 9. 品質・セキュリティ

- レシピや購入リストのデータは端末内に保持し、明示的な書き出し・共有以外では外部送信しない。分析SDK、広告、アカウント登録はMVP不要。
- iOSのサンドボックスとData Protectionを利用する。アプリ独自の暗号化を実施したと誤認させない。
- エラーメッセージは日本語で、原因と回復方法を示す。ログにレシピ本文や材料を出力しない。
- 例外やDBエラーを無視して成功扱いにしない。マイグレーション失敗時にDBを初期化しない。
- 写真のアクセス権限（`NSCameraUsageDescription` / `NSPhotoLibraryUsageDescription`）、`PrivacyInfo.xcprivacy`（`NSPrivacyTracking = false`、必要API理由のみ申告）およびApp Store申告の要否を採用API・配布形態に応じて整備する。
- UI性能の初期目標：代表的なiOS 26対応端末、レシピ500件・写真500枚・1日30メニュー・材料600行のテストデータで、一覧の初回表示2秒以内、買い物集計1秒以内を目指す。実測前の設計目標であり保証値ではない。

## 10. テストと受入基準

| ID | テスト | 合格条件 |
|---|---|---|
| T01 | レシピ登録 | 写真・材料・手順を登録し、アプリ終了後も保持される |
| T02 | 基本量の違い | 1kgの惣菜・10食の弁当・5本の玉子焼きを同一営業日に登録できる |
| T03 | 合算 | 人参400g + 0.6kgが1kgになる |
| T04 | 非互換単位 | 同一食材のgとmLを勝手に合算しない |
| T05 | 倍率 | 1kgレシピを2.5kgに変更すると数量が正確に2.5倍になる |
| T06 | 在庫 | 必要1kg・手持ち300gで不足700gを表示。過剰在庫なら不足0 |
| T07 | パック | 不足700g・500g入りで2袋。ちょうど1000gの場合も2袋 |
| T08 | 購入状態 | 購入済みチェック・手動追加品が再起動後も残る |
| T09 | 再集計 | 購入後にメニュー数量が増えると追加不足が表示される |
| T10 | 仕入先 | 仕入先別表示と未分類が正しく機能する |
| T11 | オフライン | 機内モードで登録、検索、メニュー作成、集計、購入チェックが完了する |
| T12 | バックアップ | 別環境への復元でレシピ・写真・ID・リスト・チェック状態が一致する |
| T13 | 不正ファイル | 壊れたJSON、参照不整合、未対応バージョンで既存データを失わない |
| T14 | 更新 | 旧スキーマの実データを移行できる |
| T15 | UI | Dynamic Type最大付近、VoiceOver、ダークモードで主要操作が完了する |
| T16 | 権限拒否 | 写真・カメラ権限が拒否されてもレシピ登録可能 |
| T17 | 日付 | タイムゾーン変更で保存済み営業日がずれない |

純粋Swiftの計算関数は境界値（0、負数、小数、非常に大きな値、単位不一致）を含むパラメータ化テストを実施する。永続化のテストはインメモリストアだけでなく一時ディスクストアも使う。XCUITestでは実際の保存・検索・購入チェック・復元の主要導線をカバーする。

### 10.1 店主による受入シナリオ

実際の定番料理5〜10件を登録し、営業日メニューを作り、いつもの買い物ルートで数営業日使用する。比較するのは入力時間、買い物リスト作成時間、買い忘れ、手入力修正の回数である。

- 既存レシピから3〜5品を選び、買い物リストを短時間で生成できる。
- レシピを見ながら紙のメモに材料を書き写す必要がない。
- 店主が説明書なしで購入チェック、数量修正、品目追加を行える。
- 店主自身がバックアップを作成でき、開発者とともに復元を確認できる。

## 11. 実装フェーズ

| フェーズ | 実装内容 | 完了条件 |
|---|---|---|
| 0：要件確認 | 既存アプリ試用、定番料理・仕入先・購入単位の確認、配布方法決定 | 独自開発の必要性と必須要件を確認 |
| 1：基盤 | Xcodeプロジェクト、3タブ、SwiftDataスキーマ、テスト環境、サンプルデータ | ビルドと保存・再起動テスト成功 |
| 2：最小垂直スライス | レシピの登録・編集、食材候補、日付メニュー、材料合算、購入チェック | T01〜T05、T08の主要部分成功 |
| 3：日常買い物 | 仕入先、簡易在庫、手動追加、再集計、購入単位（可能なら） | T06〜T11成功 |
| 4：データ保全・UI | 写真、バックアップ、復元、アクセシビリティ、エラー処理 | T12〜T17成功、全機能回帰 |
| 5：実店舗試用 | TestFlight等で配布、実際の営業日に使用、改善 | 店主の受入とバックアップ復元成功 |
| 6：正式利用 | 継続配布、リリースノート、保守手順 | 更新経路確立、長期利用可能 |
| 7：任意機能 | メニューセット、共有、iCloud同期、必要なら原価・改良履歴 | 実利用で需要が確認されたもののみ |

フェーズ2では写真以外のテキストレシピで早期に買い物の価値を検証する。フェーズ4まで実データを唯一の記録として保管しない。試用中も手動で控えを残す。

## 12. ビルド・配布・保守

- 開発者のMacに互換Xcodeを用意し、Gitでソースとスキーマ履歴を管理する。店主はiPhoneのみで利用できるようにする。
- Bundle IDは開発者が管理する逆DNS形式（既定例：`jp.nishigata.somekitchen`、ローカル設定で上書き可能）とする。証明書、秘密鍵、Team ID、Apple Developerアカウント情報はリポジトリに含めず、git管理外の `Config/LocalSigning.xcconfig`（テンプレート `LocalSigning.xcconfig.example` のみ追跡）またはXcode Automatic SigningでKeychainの既存証明書と連携する。
- Pull Requestまたはコミット時にビルド・単体テストを実行する。UIテストはリリース前にシミュレータと実機で検証する。
- 無料Personal Teamによる実機開発は期限付きであり、店舗の恒久利用には不向き。TestFlightも各ビルドに有効期限がある（最大90日）。
- 初期はTestFlightで試用し、恒久利用では通常のApp Store公開、要件を満たす場合の非表示（Unlisted）配布、対象条件を満たす場合のAd Hoc配布等を比較する。Unlistedはリンクを知る人が取得できるため、完全な非公開配布ではない。最適経路は開発者アカウント、Apple審査、対象利用者数を踏まえて確定する。
- リリース前にApple Developer Programの費用、審査・配布要件、署名更新の運用を確認する。
- 更新前にバックアップを促し、データ移行を検証する。バグ修正、OS更新対応、復元手順を引き継げるようREADMEを整備する。
- 店舗の実レシピをソースや公開リポジトリ、デモ画面、テストフィクスチャに含めない。

## 13. 非対象・将来拡張

MVPでは、厳密な在庫台帳、POS連携、会計、発注API、複数スタッフ・権限、複数店舗、アレルゲン判定、HACCP記録、工程スケジューリング、非線形換算、AIレシピ生成を実装しない。

中間レシピ（ソースや出汁）、原価計算、改良履歴は実利用で必要性が判明した段階で追加する。中間レシピを導入する場合には循環参照防止と集計展開のテストを追加する。アレルゲン情報は自動推定に頼らず、別途要件を策定する。

## 14. 未確定事項

| 項目 | 初期提案 | 確認先 |
|---|---|---|
| 店主の必須機能 | 仕入先別合算・簡易在庫を含む3タブ | 店主 |
| 仕入先 | スーパー・八百屋・業務用食材店など任意登録 | 店主 |
| 買い物の単位 | g/mL/個等、パック換算は必要品目のみ | 店主 |
| 配布 | TestFlightで試用、正式経路は別途決定 | 開発者 |
| 同期 | 初版なし、手動バックアップあり | 店主・開発者 |
| PWAデータ移行 | 元HTML/JSONの形式を確認して別途設計 | 開発者 |
| そめまる | 既存の正式画像を利用し、装飾を限定 | 店主 |

添付PDFは共有チャットの記録であり、実際に生成されたPWAのコード、保存データの形式、そめまるの原画像、実店舗のレシピは本計画では確認していない。本計画は実装前の設計案であり、アプリのビルド・動作・Apple審査を完了したものではない。

## 15. 参考資料

### 元資料

- 「レシピアプリ作成案.pdf」：2〜3ページ（用途・画面）、5〜6ページ（買い物リスト・材料合算・仕入先分類）、7〜8ページ（重量・食数・個数）、11〜12ページ（そめまる）、13〜15ページ（既存PWA実装案）。
- 店主の最新コメント：ワンオペのため細かな管理よりも仕入れ・買い物リストなど必要な機能を優先。

### Apple公式ドキュメント

- [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/)
- [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)
- [Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)
- [SwiftData](https://developer.apple.com/documentation/swiftdata)
- [ModelContainer](https://developer.apple.com/documentation/swiftdata/modelcontainer)
- [Schema migration (WWDC25)](https://developer.apple.com/videos/play/wwdc2025/291/)
- [Syncing model data across a person’s devices](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices)
- [PhotosPicker](https://developer.apple.com/documentation/photosui/photospicker)
- [SwiftUI presentation modifiers](https://developer.apple.com/documentation/swiftui/view-presentation)
- [Apple Developer アカウントの概要](https://developer.apple.com/jp/help/account/basics/about-your-developer-account/)
- [TestFlight](https://developer.apple.com/testflight/)
- [Unlisted app distribution](https://developer.apple.com/support/unlisted-app-distribution/)

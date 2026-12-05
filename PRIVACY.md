# プライバシーポリシー / Privacy Policy

**最終更新日 / Last Updated:** 2026-12-05  
**対象アプリ / Application:** 染の台所帖（SomeKitchen）  
**開発者 / Developer:** Rio Fujita

---

## 日本語（Japanese）

### 1. 基本方針
「染の台所帖」（以下「本アプリ」）は、利用者のプライバシーを最大限に尊重し、**完全オフライン・端末内ローカル完結**で動作するよう設計されています。開発者が利用者の個人情報や入力データを収集・外部送信・販売することはありません。

### 2. 収集しない情報
本アプリは、以下の情報を一切収集・外部送信しません。
- 氏名、メールアドレス、電話番号、住所などの個人を特定できる情報
- 利用者が登録したレシピ、食材、仕入先、メニュー計画、買い物リスト、メモ、写真データ
- 位置情報、端末識別子（IDFA など）、利用状況ログ、クラッシュ解析データ
- 広告配信やクロスアプリトラッキングを目的としたデータ

本アプリには外部解析 SDK・広告 SDK・クラウド同期サーバーは一切組み込まれていません。

### 3. 端末内に保存されるデータ
本アプリで入力・作成されたすべてのデータ（レシピ、食材マスター、カテゴリ・仕入先、営業日メニュー、買い物リスト、アプリ設定、添付写真）は、利用者ご自身の端末内ストレージ（SwiftData ローカルデータベース、アプリサンドボックス内写真フォルダ、および `UserDefaults`）のみに保存されます。

### 4. カメラおよび写真ライブラリへのアクセス
本アプリは、利用者が料理の完成写真をレシピへ添付する操作を行った場合にのみ、以下の権限を使用します。
- **カメラ（`NSCameraUsageDescription`）**: 料理の完成写真を撮影してレシピに保存するため
- **写真ライブラリ（`NSPhotoLibraryUsageDescription`）**: 端末内の写真を選択してレシピに追加するため

取り込んだ写真は端末内で長辺 2048px 以下へリサイズされ、**EXIF・GPS 位置情報・TIFF メタデータを除去したうえで**アプリ専用ストレージに保存されます。これらの写真が開発者や第三者のサーバーへ自動送信されることはありません。

### 5. 利用者の明示的な操作による書き出し・共有
本アプリには以下のユーザー主導機能があります。
- **バックアップ書き出し（`.somekitchenbackup`）**: 利用者が「設定」→「バックアップと復元」から手動で保存先（ファイルアプリ、iCloud Drive 等）を選択した場合にのみ、選択先へバックアップファイルを書き出します。
- **買い物リスト共有（Share Sheet）**: 利用者が共有ボタンを押し、共有先アプリを明示的に選択した場合にのみ、買い物リストのテキストを共有先へ渡します。

書き出し・共有先のサービスにおけるデータの取り扱いは、各サービス提供者のプライバシーポリシーに従います。

### 6. データの削除と管理
利用者は、アプリ内の編集・削除機能によって個別のデータを削除できるほか、端末から本アプリをアンインストールすることで端末内のアプリデータをすべて削除できます。

### 7. 子どものプライバシー
本アプリはいかなる利用者（13歳未満の子どもを含む）からも個人情報を収集しません。

### 8. プライバシーポリシーの変更
法令の改正や本アプリの機能変更に伴い、本ポリシーを改定する場合があります。重要な変更がある場合は、本リポジトリ上で最新の内容を公開します。

### 9. お問い合わせ
本アプリのプライバシーに関するご質問・ご要望は、以下までご連絡ください。
- GitHub Issues: https://github.com/rioriost/some-kitchen/issues
- Email: rio_itunes@rio.st

---

## English

### 1. Overview
**SomeKitchen ("染の台所帖")** is designed to operate **100% offline and locally on your device**. The developer does not collect, transmit, sell, or share any personal information or user content.

### 2. Data We Do Not Collect
This app does **not** collect or transmit:
- Personal identifiers (name, email address, phone number, physical address, etc.)
- User-entered content (recipes, ingredients, suppliers, menu plans, shopping lists, notes, or photos)
- Location data, advertising identifiers (IDFA), usage analytics, or telemetry
- Any data for advertising or cross-app tracking (`NSPrivacyTracking = false`)

The app contains no third-party analytics SDKs, advertising frameworks, or remote backend servers.

### 3. On-Device Data Storage
All data created in the app (recipes, master data, menu plans, shopping lists, preferences, and attached photos) is stored exclusively in your device's local app sandbox (SwiftData SQLite store, local photo directory, and `UserDefaults`).

### 4. Camera and Photo Library Access
Camera and Photo Library permissions are requested only when you choose to attach a dish photo to a recipe:
- **Camera**: To capture a photo of a prepared dish for your recipe.
- **Photo Library**: To select an existing photo for your recipe.

Saved photos are resized locally (max 2048 px on the long edge) and **stripped of EXIF, GPS location, and TIFF metadata** before being stored in the app's local sandbox. Photos are never uploaded automatically.

### 5. User-Initiated Export and Sharing
- **Backup Export (`.somekitchenbackup`)**: Created and saved only when you manually export via *Settings → Backup & Restore* to a destination you choose (e.g., Files or iCloud Drive).
- **Shopping List Sharing (`ShareLink`)**: Shared as plain text only when you tap the Share button and choose a destination app.

Data sent to third-party apps or storage providers through your manual actions is governed by those providers' respective privacy policies.

### 6. Data Deletion
You can delete individual records inside the app at any time, or uninstall the app to remove all local app data from your device.

### 7. Children's Privacy
This app does not collect personal information from anyone, including children under 13.

### 8. Changes to This Policy
This Privacy Policy may be updated as the app evolves. The latest version will always be published in this repository.

### 9. Contact
If you have questions about this Privacy Policy, please contact:
- GitHub Issues: https://github.com/rioriost/some-kitchen/issues
- Email: rio_itunes@rio.st

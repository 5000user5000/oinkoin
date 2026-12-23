# 安全與私隱

## Phase 0 現有行為

這一節是改版前的紀錄，部分內容已不適用，例如 Pro、F-Droid 版現在沒有移除網路權限，公告與回饋入口也已移除。目前的行為以「改版後的狀態」為準。

- SQLite 與偏好留在 Android 應用程式資料目錄。靜態追查未看到 App 主路徑的帳務上傳、廣告 SDK、遙測整合或銀行登入。公告從包內素材載入，支援、評價、隱私連結與貢獻者頁可交給外部程式開啟。套件鎖定有間接 `http`；有套件及權限本身不等於執行時會上傳。先前以 OSV 的 Pub feed 比對兩份鎖檔，當時無已列版本命中。實際 release 的原生相依、合併後 manifest、行為與 APK 簽章仍需驗證。
- 主 manifest 宣告 `INTERNET` 及生物辨識權限。Pro、Alpha、F-Droid 原始設定移除網路權限；debug/profile 也有開發用網路宣告。[主 manifest](../android/app/src/main/AndroidManifest.xml) · [F-Droid manifest](../android/app/src/fdroid/AndroidManifest.xml)
- Android 原始 manifest 未定義 `allowBackup`、`fullBackupContent` 或 `dataExtractionRules`。在支援的裝置和備份設定下，系統備份可處理資料庫、偏好和部分 App 檔案。Android 12 以上部分製造商仍會進行裝置間移轉，即使停用雲端備份。正式版本需設符合版本的排除規則，並在 vivo 檢查系統備份和換機路徑。[Android Auto Backup](https://developer.android.com/identity/data/autobackup) · [Android 備份安全指引](https://developer.android.com/privacy-and-security/risks/backup-best-practices)
- CSV 解析與備份／還原診斷可能記錄金額、資料值、路徑或錢包名稱。Talker 保存歷史並可在設定開啟。App 鎖是 UI 驗證，資料庫、桌面小工具及可分享的檔案有各自的資料邊界。快速記帳捷徑另走根導覽，與 App 鎖的冷啟動時序需用合成資料在實機驗收。[記錄器](../lib/services/logger.dart) · [CSV 匯入](../lib/services/csv_import_service.dart) · [捷徑](../lib/main.dart) · [App 鎖](../lib/shell.dart)
- 既有選用加密經 `BackupService` 的舊檔序列化和密碼流程。備份頁保存會供自動備份使用的密碼衍生值於 SharedPreferences，故須視作敏感物件；它也不應進入系統備份。手動儲存、分享前建立的檔案與自動備份會套用既有加密設定。啟用加密但缺少密碼時會停止寫入。原始資料庫副本是明文。舊流程可保留為受控相容讀取，雲端加密、可攜復原與驗證應採附件規格所要求、經實測的流程。[備份頁](../lib/settings/backup-page.dart) · [備份服務](../lib/services/backup-service.dart)
- 還原前的復原點存在 Android 的 App 私有 `noBackupFilesDir`。Android Auto Backup 排除該目錄，匯出時才依使用者當下的備份設定套用加密。原有 SQLite 與偏好設定的系統備份規則另有待驗收事項。[Android Auto Backup 檔案規則](https://developer.android.com/identity/data/autobackup#Files)

## 改版後的狀態

- 正式版宣告 `INTERNET`，唯一用途是使用者按下「更新股價」時下載收盤價。`usesCleartextTraffic="false"` 禁止未加密連線。
- 股價下載的邊界（[stock-prices.dart](../lib/finance/stock-prices.dart)）：
  - 只連到證交所 `openapi.twse.com.tw` 與櫃買中心 `www.tpex.org.tw` 的固定網址，使用系統憑證驗證，不跟隨轉址。
  - 下載整份公開清單後在本機比對代號，請求不含持股、金額或識別資料。對方仍會知道這個 IP 位址下載過清單。
  - 連線 15 秒、整體 30 秒逾時，內容上限 4 MB，在另一個 isolate 解析。
  - 只採用格式正確的正數價格。任何錯誤都保留原本的價格。
  - 沒有排程，也不會在開啟頁面時自動更新。一小時內重按不會再下載。
- 設定 `allowBackup="false"`、`fullBackupContent="false"`，並以 [data_extraction_rules.xml](../android/app/src/main/res/xml/data_extraction_rules.xml) 排除 Android 12 以上的雲端備份與裝置轉移。換手機請使用 App 的備份與還原。廠牌自有的換機工具仍待實機確認。
- 資料庫、錢包與備份的日誌不記錄金額、交易標題與錢包名稱。新增或點選標籤時，標籤名稱會寫進日誌。日誌可在設定中查看。
- 匯出檔放在暫存目錄 `astra_export`，下次匯出前清除上一次的檔案。
- App 本身不排程背景工作，也不輪詢。合併後的 manifest 仍有 `WAKE_LOCK`、`RECEIVE_BOOT_COMPLETED`、`FOREGROUND_SERVICE` 和 `ACCESS_NETWORK_STATE`，來自桌面小工具套件使用的 WorkManager。
- 固定存檔預設不加密，存在共用資料夾時，其他取得檔案權限的 App 可能讀得到。備份含完整帳務，建議開啟「備份加密」。

以上各點說明程式碼現況，驗證範圍見 [TESTING](TESTING.md)。上面「Phase 0 現有行為」保留為改版前的紀錄。

## 已知弱點

- 備份加密：密碼只經過一次 SHA-256，沒有加鹽，短密碼容易被暴力猜出。加密沒有防竄改檢查。請使用長密碼。
- 畫面沒有阻擋截圖，切換 App 的預覽可能露出金額和備註。
- 備註預設顯示在清單上。右上角的「隱藏金額」會一併隱藏清單上的備註，記錄名稱仍會顯示。
- App 鎖預設關閉，而且只擋畫面。手機裡的資料庫沒有加密。
- 目前只有除錯金鑰簽署的測試版 APK，可被除錯。開啟 USB 除錯時，已獲授權的電腦能讀出帳本。長期使用前應改用正式簽章版。
- 套件漏洞比對只涵蓋 Dart 套件，沒有涵蓋 Android 原生相依套件，也沒有做過滲透測試。

## 後續安全驗收

- 按 Android 版本覆蓋雲端 Auto Backup、裝置轉移和應用程式共用檔案。從系統備份、日誌、崩潰資訊、普通匯出與 Git 排除財務原檔、憑證、OAuth 資料、密碼衍生值、金鑰和復原秘密。設備選定的共用資料夾與 App 私有目錄需分別驗證。
- 本機驗證、選擇性資料隔離、雲端 OAuth 採最小權限。附件指定使用官方認證、經維護的加密函式庫與 Android Keystore、本機加密、獨立跨裝置復原和金鑰輪替。功能關閉或帳號中斷時，正常記帳仍可用。
- 正常備份路徑不允許以明文作外部傳輸。檔案格式及可攜復原驗收見 [RECOVERY](RECOVERY.md)。新本機格式檢查校驗碼以偵測損毀。這項檢查與後續的雲端認證加密是不同的驗收項目。

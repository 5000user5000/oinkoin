# 本機與雲端備份

## 現有實作

[BackupService](../lib/services/backup-service.dart) 依次讀取全部交易、分類、週期規則、標籤關聯、錢包、帳本和預算，附上經 allowlist 篩選的可攜偏好與自訂幣別，序列化到 [Backup model](../lib/models/backup.dart)。目前是跨所有 Profile 的快照，順次讀多個集合，缺少整包讀取的獨立交易邊界。套件、App 版本與資料庫版本是檔案資訊，另需獨立格式及加密格式版本。

- 手動儲存可走自訂目錄或 Android SAF。[BackupDirectoryService](../lib/services/backup-directory-service.dart) 和 [MainActivity](../android/app/src/main/kotlin/com/example/piggybank/MainActivity.kt) 使用系統授權和 staging 檔。分享入口交給外部分享目標，行為與加密狀態見 [SECURITY](SECURITY.md)。
- 自動 JSON 備份預設關閉。記帳頁初始化或回復時檢查，超過上次備份一小時或無備份才建立，沒有 OS 排程或上傳紀錄。保留選項是永久、7 日、30 日，現有清理依檔案修改時間且只在備份加密開啟時進入。控制器從無 UI context 的路徑呼叫時，備份回傳失敗也可能繼續清理。固定檔名可能覆蓋舊快照，需在新版本驗證成功後才更新最新版本與清理。
- 原始 SQLite snapshot 用 `VACUUM INTO`，可隨資料庫寫入更新固定 `oinkoin_database.db`。它是另一條進階診斷／本機保存路徑，檔案涵蓋整庫。遷移前保護檔又是獨立流程。
- 可重用 SAF、既有模型與舊格式讀取、偏好 validator 和 UUID 映射。現有全量查表、原始 DB、副本覆蓋和合併式還原不能直接作為選擇性雲端入口。

## 附件 §32 的實作基線

| 階段 | 交付與驗收 |
| --- | --- |
| A 現況稽核 | Phase 0 已盤點備份入口、格式、加密責任、恢復與系統機制。實機與故障情境仍待測。 |
| B 本機版本化 | provider 獨立格式、穩定備份 ID、App／schema／格式／加密版本、建立時間、選擇範圍、交易數與驗證資訊。先 staging，驗證後才發布可用快照。備份和還原都驗證內容、原幣合計及結構。 |
| C 明確選擇 | Profile 為預設選擇邊界，新 Profile 預設排除。依明確允許的帳本、類型與資料關聯匯出。缺依賴時預覽並把該轉帳／關聯列為排除或阻擋，讓使用者確認範圍，不自動擴大。錢包子集合之跨邊界轉帳、共用分類、退款、拆分、週期與預算需用合成資料驗證。獨立目標、資產與附件等模型建立後再納入。 |
| D 可攜加密 | 依附件選用維護中具認證的函式庫和可攜復原設計。敏感 metadata 留在加密內容，金鑰與回復資訊分開保存。上線前以新裝置實際復原，詳見 [RECOVERY](RECOVERY.md)。 |
| E Cloud provider | 先提供本機與 Google Drive，介面包含上傳、列舉、讀取、刪除、取消與錯誤狀態。Drive 使用官方 OAuth，優先 `drive.appdata`，應用程式須提供自行瀏覽與復原，因為 Drive 網頁一般資料夾不顯示這個空間。新增整合時補 Google Cloud/OAuth 設定文件。WebDAV、OneDrive 後續評估。[Google Drive 應用程式資料](https://developers.google.com/workspace/drive/api/guides/appdata) |
| F 排程與保留 | 手動、每日、每週、每月和寫入觸發合併，WorkManager 以網路、充電及電量等條件執行，失敗退避。區分待處理、最後嘗試、最後成功、檔案大小、所選範圍、provider 和可操作錯誤。雲端驗證完成才標記成功與清理，保留最後一個有效版本和手動鎖定版。建議初始保留 7 日、4 週、12 月各區間版本，可再調整。[WorkManager 排程](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work) |
| G 驗證 | 上傳中斷、逾時、取消、授權過期、無網路、本機／雲端空間不足、空快照、損毀、選擇隔離、失敗復原與換機。停用須取消排程與待上傳工作，斷開帳號與刪除備份是兩個獨立動作。 |
| H 雙向同步 | 放到備份穩定後。UUID 可以沿用於交易，但還需其他實體識別、跨重啟變更日誌、刪除 tombstone、裝置識別、去重、版本協議及人工衝突處理。 |

預覽只揭露使用者已允許查看的財務資訊，提供選擇帳本、類型、筆數和未滿足依賴。選擇性打包測試需要檢查解包後的資料內容，包含共用分類計數、匯率與偏好、檔名、檔案清單及備註等間接欄位。完整帳本的備份仍可由使用者明確選取。

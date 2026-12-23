# SQLite 資料庫與遷移

## 現有 schema

Android 上使用 app 私有資料庫路徑，檔名 `movements.db`。[SqliteDatabase](../lib/services/database/sqlite-database.dart) 目前版號 **41**（Phase 0 的基線為 v37）。[SQLite migration service](../lib/services/database/sqlite-migration-service.dart) 定義以下九張表。新安裝只建立預設帳本和錢包，不預建分類。

| 表 | 主鍵 | 主要內容與關聯 |
| --- | --- | --- |
| `profiles` | 自增整數 `id` | 帳本名稱、預設旗標、顏色、排序。 |
| `wallets` | 自增整數 `id` | `profile_id`、開帳金額、幣別、預設／內建／隱藏／封存旗標與排序。餘額由查詢計算。 |
| `records` | 非空文字 `id` | 交易 UUID、UTC 毫秒與時區、REAL 金額、標題和備註、分類名稱／類型、來源及目的錢包、入帳金額、帳本、週期關聯。 |
| `categories` | `(name, category_type)` | 全域分類、圖示、顏色、排序、封存及使用統計。分類可同名但類型不同。 |
| `records_tags` | `(record_id, tag_name)` | 交易和文字標籤的關聯。 |
| `recurrent_record_patterns` | 文字 `id` | 週期規則模板、開始／結束／上次同步時間、時區、標籤、帳本與兩邊錢包、客製間隔。 |
| `budgets` | 自增整數 `id` | 帳本、目標、週期與時區，分類、標籤與錢包篩選以 JSON 文字儲存，保留舊版排除標籤欄位。 |
| `finance_items` | `(profile_id, id)` | 存款基準、基金、放入與取出、願望、里程碑、股票、買賣和其他資產。每列有 `kind`、`position` 與 JSON `data`，刪除帳本時由觸發器清除。 |
| `csv_import_batches` | 文字 `id` | 目標帳本、來源內容辨識值、匯入時間及 UUID 到來源資料列的 JSON 對應。依帳本與來源建立索引，刪除帳本時清除該帳本匯入紀錄。 |

Profile 是可切換的帳本範圍，wallet 是範圍內的資金容器。現有 schema 有多個可為空的關聯欄位，主鍵之外的關聯由程式管理。新建表 SQL 中無外鍵宣告或針對 profile、時間、錢包的顯式索引。本機 SQLite 的查詢計畫顯示日期區間加帳本篩選時會掃過交易主鍵索引。分類使用次數與最後時間由三個交易觸發器維護，另一個觸發器會清除已刪除交易的標籤。部分 API 省略 profile ID 時會查所有帳本，選擇性備份必須使用專門且明確限定範圍的查詢。全域分類使用次數和最後使用時間也需依匯出範圍重算或省略。

## 遷移、寫入與既有保護

- `onUpgrade` 按版本執行遷移。v23/v27 導入並補填帳本，v34 修正分類計數與觸發器，v35 將交易 ID 轉成 UUID、遷移標籤關聯並重建觸發器，v36 保留舊預算標籤語意，v37 是占位版本，v38 建立 CSV 匯入紀錄表、查詢索引及刪除帳本時的清理觸發器，v39 清理未使用的舊預設分類，v40 新增 `finance_items` 表，並在 `records` 與 `recurrent_record_patterns` 加上可為空的 `allocation`（由誰付錢，空值代表自動判斷）。v41 在同樣兩張表加上可為空的 `note_hidden`（1 代表清單不顯示備註）。舊資料庫升級和舊 JSON 還原為不同的相容性路徑。
- 升級前盡力建快照，包含 `VACUUM INTO`、相容的檔案副本路徑、`quick_check` 和關鍵資料表筆數比較。快照失敗時現有設計仍嘗試升級。升級失敗時會嘗試回復已驗證的副本。這條路徑和一般備份的保留及用途不同。
- `safeAlterTable` 目前會記錄並吞下 ALTER 例外。應以合成舊庫驗證「重複欄位可通過，其他 ALTER 錯誤會阻止版本升級」，避免 schema 不完整卻繼續使用。
- `addRecordsInBatch` 和 `addRecordsInBatchNoDuplicateCheck` 將交易與標籤批次寫入包在 SQLite 交易中。CSV 的依賴和來源紀錄與交易一併提交。備份合併在同一筆 SQLite 交易內完成。還原的通知延後到提交後，失敗會保留帳務和原設定。刪除帳本等其他跨方法流程仍需逐條檢查交易邊界。
- 以 UUID 進行交易辨識。錢包、帳本和預算的整數 ID 跨裝置需要映射。完整轉帳應保留原始單筆交易和雙端依賴，單端顯示用交易副本不可成為持久資料。

## Phase 0 驗證與後續

在本機 Python SQLite 3.50.4 直接執行原始碼的七段建表、四段觸發器，以及抽取的錢包餘額查詢。合成資料驗證通過分類編輯／移動、刪除標籤、帳本篩選、跨幣別餘額、截止時間與快照完整性。此驗證的 v37 由測試設定，Flutter 的 `onCreate`、版本升級及 Android 裝置 SQLite 仍見 [TESTING](TESTING.md)。

後續 schema 變更須核對新裝與歷史遷移的列結構、資料語意及可重試性。新增外鍵或索引前先量測及診斷既有孤兒資料，遷移前後確認交易 UUID、原始幣別合計與錢包餘額。

# Astra Ledger 架構

## 現有基線

本次稽核的 Oinkoin 基線為 `1.22.0+8170`、提交 `d77b44a2`。本地分支和本地的 `origin/master` 指向同一提交，提交及檔案樹與先前核對的 [Oinkoin 官方提交](https://github.com/emavgl/oinkoin/commit/d77b44a25b7ed458f69317ff438140824cd915b9) 一致。稽核開始時未發現已追蹤的產品程式修改。工作區有使用者的歷史明細與彙總，之後加入 `PROJECT_SPEC.md`；若另一分支或 APK 帶有個人化程式，本次基線無法反映其差異。

| 區域 | 現有責任與入口 |
| --- | --- |
| 啟動 | [main.dart](../lib/main.dart) 初始化時區、語系、主題、SharedPreferences、帳本、錯誤記錄、桌面捷徑和資料庫寫入後的回呼。 |
| 導覽（改版後） | [shell.dart](../lib/shell.dart) 的分頁為首頁、日曆、分析、財務，中央按鈕開啟 [AddRecordPage](../lib/records/add-record-page.dart)。設定、分類、錢包與個人檔案由右上角進入。新畫面共用 [Ledger](../lib/services/ledger-query.dart) 查詢與加總。 |
| 財務 | [finance](../lib/finance)：`finance-items` 定義資料，`finance-summary` 與 `portfolio` 是不碰資料庫的純計算，`finance-service` 負責讀寫，`stock-prices` 是唯一會連網的地方，其餘為畫面。 |
| 導覽（改版前） | [shell.dart](../lib/shell.dart) 以每分頁 Navigator 和控制器保留狀態，現有主要頁籤是記帳、錢包、分類、預算、設定。錢包與預算可隱藏。分析由記帳頁進入，新增交易主要由動作按鈕和捷徑觸發。 |
| 狀態 | [ServiceConfig](../lib/services/service-config.dart) 提供共享的資料庫介面、偏好與 ValueNotifier。[ProfileService](../lib/services/profile-service.dart) 控制目前帳本，啟動優先選預設帳本。頁面主要透過 StatefulWidget、控制器與通知更新。 |
| 記帳與分析 | [記帳控制器](../lib/records/controllers/tab_records_controller.dart) 查詢、切換範圍、套用篩選與匯出。[交易編輯頁](../lib/records/edit-record-page.dart) 管理輸入與寫入。分析在 [statistics](../lib/statistics)，預算在 [budgets](../lib/budgets)。 |
| 持久層 | [DatabaseInterface](../lib/services/database/database-interface.dart) 是資料庫入口，[SqliteDatabase](../lib/services/database/sqlite-database.dart) 實作查寫。Android 使用 sqflite，桌面可用 FFI。貨幣偏好、匯率與 UI 狀態存在 SharedPreferences。 |
| Android | [MainActivity](../android/app/src/main/kotlin/com/example/piggybank/MainActivity.kt) 提供 Flutter MethodChannel、桌面小工具操作和系統文件選擇器。原生小工具與原生版型在 `android/app/src/main/`。 |
| 跨平台與發布 | `ios/`、`linux/`、`macos/`、`windows/` 保留上游入口。Android flavor、套件鎖定及簽章見 [BUILD](BUILD.md)。`appium/` 為獨立測試專案，`website/`、`fastlane/`、`metadata/` 主要屬發布與網站。 |

## 資料流與當前成本

- 新增、編輯交易經由頁面和資料庫服務，相關寫入再通知錢包、預算、小工具、匯率或本機資料庫快照等路徑。這個通知是程序內回呼，沒有跨重啟的上傳佇列、同步游標或保證全寫入覆蓋的事件表。
- 分析多依賴載入後的 Dart 分組、篩選和換算。部分缺匯率路徑會使用原數值，詳見 [FINANCIAL_RULES](FINANCIAL_RULES.md)。SharedPreferences 與 Flutter UI 的耦合應由測試先固定行為，再按實際需求抽離純計算。
- 全量匯入、備份與部分查詢會把資料集放入記憶體。以合成 10,000 與 100,000 筆量測查詢、冷啟動及匯入體感，再決定索引、分頁、SQL 聚合或背景 isolate。

## 擬採用的增量設計

1. 保留現有資料庫、Flutter 導覽和偏好架構。先把匯入預覽、驗證、提交與撤回收斂成明確流程，保存來源與匯入批次。共用既有欄位解析與序列化，交易寫入由實際 SQLite 驗證。
2. 在需要時加入可測的財務運算入口。輸入包含金額、幣別、匯率、時段與歷史覆蓋狀態。預算、統計、匯入驗證與備份核對共用相同定義。
3. 在穩定的交易、資料範圍和空值規則上演進導覽、日曆與分析。沿用各分頁 Navigator、日期元件、交易編輯、篩選與圖表。詳細差距見 [FEATURES](FEATURES.md)。
4. 選用雲端功能共用一個可驗證的版本化備份格式，設資料選擇、恢復驗證、儲存 provider 與排程邊界。SQLite 繼續作為權威來源。各階段見 [BACKUP](BACKUP.md)。

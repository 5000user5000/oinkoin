# 測試基線與驗收

## Phase 0 已執行

| 檢查 | 結果與範圍 |
| --- | --- |
| Git baseline 與資料邊界 | 核對提交、Git tree、上游與工作區。私人資料維持未追蹤，個人金額未寫入本次文件。 |
| SQLite 合成 smoke check | 在 Python SQLite 3.50.4 執行由 Dart 原始碼讀取的七張表 DDL、四個觸發器、錢包餘額查詢。通過分類筆數（新增、一般編輯、分類轉移、刪除）、標籤清理、帳本篩選、跨幣別兩端餘額、截止日、`VACUUM INTO` 與 `quick_check`。以合成規格版號驗證快照保留，未呼叫 Dart 遷移。 |
| 私人 CSV 唯讀核對 | 本機以十進位對照規格 §24 五項數字，以及 54 個有資料月份，均相符。近期批次已完全包含。未匯入任何 App 資料庫。 |
| 既有 Flutter 檢查 | 已盤點測試原始碼。執行環境未找到 Flutter、Dart、ADB 或 Android SDK，`/usr/libexec/java_home` 未找到 Java Runtime。Flutter pub get、analyze、test 與 APK 建置尚未執行。 |

## 既有自動測試涵蓋

| 區域 | 可沿用的測試 | 缺口 |
| --- | --- | --- |
| schema／資料完整性 | [database](../test/database)、[profiles](../test/profiles)、[wallets](../test/wallets)、[批次交易](../test/batch_records_operations_test.dart) | 跨多步寫入的故障注入、舊資料升到最新版本的裝置驗證、孤兒資料治理與長期規模。 |
| 匯入／匯出 | [CSV service](../test/csv_import_service_test.dart)、[CSV 整合](../test/csv_import_integration_test.dart)、[v38 遷移](../test/database/csv_import_migration_test.dart)、[CSV export](../test/csv_service_test.dart)、PDF 與 Sankey 測試 | Phase 1 已測同檔確認、競爭寫入、合法相同交易、零元支出、帳本隔離、失敗回滾、原始資料來源與遷移。來源部分重疊、匯入後撤回與實機操作仍需另驗。 |
| 備份／還原 | [backup](../test/backup) 有 JSON、密碼、舊資料、UUID、標籤、SAF mock、偏好和保留案例 | 實機來源提供者、選擇性範圍、完整性、重試、回滾、系統備份、雲端失敗與跨裝置復原。 |
| 財務核心 | [截止日餘額](../test/wallets/wallet_balance_as_of_test.dart)、[單端轉帳](../test/single_side_transfer_totals_test.dart)、[預算多幣別](../test/budget_multicurrency_test.dart)、[儲蓄預算](../test/budget_savings_net_test.dart)、[最近匯率](../test/latest_transfer_exchange_rates_test.dart)、[零元](../test/zero_amount_records_test.dart) | 精確金額與缺匯率、確認零消費／缺資料、部分退款、拆分、不同週期分母、薪資週期、資產與還款。 |
| UI 與日期 | 既有 widget 測試涵蓋顯示隱私、鍵盤輸入、導覽、圖表、語系、時區、週期與未來日期；[appium](../appium) 是獨立 Android 測試專案。 | 真實裝置的長按捷徑和 App 鎖、批次匯入長時間反應、換機、核心導覽與大字級驗收。 |

## Phase 1 CSV 驗證

在 macOS 的隔離副本使用 Flutter 3.50.3，跑過 CSV、批次交易、SQLite 遷移、備份、帳本和錢包的 387 項測試。SDK 需要在該副本重新解析測試依賴，儲存庫的依賴清單和鎖檔保留原版本。修改檔案的靜態分析只有上游 Material 套件的兩則棄用資訊。Android 與 vivo 實機測試仍待執行。

## Phase 1 本機備份驗證

同一 macOS 測試環境通過 394 項備份、還原、匯入、帳本、錢包及 SQLite 回歸測試。記帳控制器以 `TZ=Europe/Vienna` 另通過 57 項，主機預設時區與該測試指定時區不一致時，週期交易的日期斷言會失敗，已在前一提交重現。

受測路徑包含舊 JSON 的相容性、新檔被改動／截斷及不支援版本時拒絕寫入、並行備份使用不同檔名、SAF mock 的驗證參數和寫入失敗後跳過清理。Android SAF 原生讀回、OEM 文件提供者及 vivo 換機尚需實測。

## Phase 1 帳務還原回滾

macOS 隔離副本通過 397 項備份、還原、匯入及資料庫相關測試。記帳控制器以 `TZ=Europe/Vienna` 另外通過 57 項。還原測試在預算寫入階段注入失敗，逐表比對原資料，核對設定和變更通知，並用同一份已預檢備份重試。一般轉帳、週期轉帳缺少目的錢包及兩端相同都會回滾。也驗證儲存設定失敗與帳務成功會得到不同結果。vivo 實機仍待驗證。

## Phase 1 還原前復原點

macOS 隔離副本通過 408 項相關測試。新增合成案例驗證復原點保存合併前的交易與設定、可依設定加密匯出、無法建立復原點會停止寫入、下一次還原失敗時已保留的復原點仍可讀，以及清除私有復原檔不會影響另存的外部副本。Android 私有目錄、分享與 vivo 實際復原仍待裝置驗收。

## Phase 1 還原衝突預覽

macOS 隔離副本通過 412 項相關測試。合成資料涵蓋新增、相同、衝突、重複 ID 和舊格式交易。SQLite 整合測試在首次預覽後新增同 ID 交易，驗證舊確認不會寫入、產生復原點或發出資料變更通知。重新預覽並確認後，既有交易金額會保留。到 vivo 上驗收時，先用測試帳本備份一筆交易，再修改該筆的金額並開啟舊備份，核對差異清單、金額隱私開關、取消以及確認後保留的金額。

## 本機建置後的驗收順序

1. 用 [BUILD](BUILD.md) 的工具版本與 flavor 安裝 debug APK，記錄 Flutter／Dart、Android、SQLite、vivo 型號和 APK ID。執行 `flutter analyze` 和 `flutter test`；較快的基線指令列於下。
2. 空白帳本先測新增／編輯收支、零元、支出與入帳金額不同的轉帳、帶標籤的週期交易。啟動與回到 App 的操作、時區、繁中和幣別顯示都要核對。
3. 匯入合成的小檔，含中文 BOM、兩筆內容相同的不同來源紀錄、半途失敗、日期格式錯誤、零元支出及重試。核對來源、筆數、原幣收支、餘額和分類，測匯入及還原的回滾後再接觸真實帳本。
4. 備份測本機／SAF、佔用空間、失效授權、務必保留上一個可用檔、實際還原到空白 App。檢查不應外流的資料在日誌、系統備份與所得檔案均被排除。系統 Auto Backup 和換機移轉需覆蓋 Android 11 或更早及 Android 12 以上適用分支、目標 vivo 需要至少一台。
5. 量測合成 1 萬與 10 萬筆的冷啟動、查詢、展開月份、CSV 預覽和匯入、備份時間與記憶體。之後再記錄 Oinkoin 現有行為與改版間的可比較差異。

```sh
flutter test test/database test/profiles test/wallets test/backup
flutter test test/csv_import_service_test.dart test/csv_import_integration_test.dart
flutter test test/single_side_transfer_totals_test.dart test/budget_multicurrency_test.dart test/budget_savings_net_test.dart
```

備份或雲端各里程碑增加對應的失敗注入與回復測試。[BACKUP](BACKUP.md) · [RECOVERY](RECOVERY.md) · [THREAT_MODEL](THREAT_MODEL.md)

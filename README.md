<p align="center"><img src="docs/images/icon.png" alt="Astra Ledger 圖示：從帳本裡冒出來的星星" width="112"></p>

# Astra Ledger

清爽、為日常設計的個人記帳 App。記帳之外，也告訴你存款裡哪些錢能動、想買的東西什麼時候買得起。以新台幣為預設，資料只留在你的手機裡。

<p align="center">
  <img src="docs/images/demo.gif" alt="操作示範：開啟 App、用旅遊基金記一筆、查看存款用途、目標與持股" width="270">
</p>

> 畫面中的帳務都是虛構的，股票名稱與收盤價為公開資訊，不是投資建議。

## 畫面

| 首頁 | 記一筆 | 分析 | 深色模式 |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/home.png" width="200" alt="首頁，顯示本月還能花多少"> | <img src="docs/images/add.png" width="200" alt="記一筆畫面，顯示這筆由旅遊基金付"> | <img src="docs/images/insights.png" width="200" alt="分析頁，圓餅圖與同期比較"> | <img src="docs/images/home_dark.png" width="200" alt="深色模式的首頁"> |

| 存款的用途 | 每月計畫 | 願望與里程碑 | 股票與 ETF |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/savings.png" width="200" alt="財務頁，存款分成可花、儲蓄、基金與緊急預備金"> | <img src="docs/images/plan.png" width="200" alt="用拉桿決定每月收入怎麼分"> | <img src="docs/images/goals.png" width="200" alt="願望清單與里程碑的進度"> | <img src="docs/images/stocks.png" width="200" alt="持股、均價、現價與損益"> |

| 新增分類 | 選擇月份 | 日曆 | 每月預算 |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/category.png" width="200" alt="新增分類，內建圖示依用途分組"> | <img src="docs/images/period.png" width="200" alt="展開整年的月份按鈕"> | <img src="docs/images/calendar.png" width="200" alt="日曆，顯示每天的支出"> | <img src="docs/images/budget.png" width="200" alt="用拉桿調整每月預算"> |

| 第一次開啟的導覽 | 新手教學 | 每個功能的步驟 |
| :---: | :---: | :---: |
| <img src="docs/images/tour.png" width="200" alt="導覽點亮記一筆按鈕，旁邊有一句說明"> | <img src="docs/images/guide.png" width="200" alt="新手教學，依主題列出每個功能"> | <img src="docs/images/guide_topic.png" width="200" alt="里程碑的使用步驟，下方有去試試按鈕"> |

## 功能

**第一次使用**
- 第一次打開時有不到一分鐘的導覽，隨時可以略過。
- 「設定 → 新手教學」列出每個功能的步驟，按「去試試」就會帶你到那個畫面。

**記帳**
- 金額、分類、日期、名稱都在同一頁，可以連續記好幾筆。
- 記到一半可以直接新增分類。
- 內建 154 個圖示，輸入「衣服」就會先挑好上衣。也能用一個字或表情符號。
- 紀錄的備註直接顯示在清單上，不想顯示的可以逐筆關閉，隱藏金額時也會一併藏起。
- 常記的項目點一下就填好，另有加減計算、標籤與固定週期。

**看錢花去哪**
- 首頁直接告訴你這個月還能花多少，每天大約多少。
- 分析可看月、近六個月、年或自訂範圍，附圓餅圖和趨勢。
- 和上個月比較時只比同樣的天數，月初也看得準。
- 日曆顯示每天的支出。

**預算**
- 用拉桿調整每月預算，旁邊會列出你平常一個月花多少。
- 也可以替個別分類設定預算。

**存款與目標**
- 輸入一次存款，之後跟著記帳自動加減，分成本月可花、一般儲蓄、基金和緊急預備金。
- 每月計畫用拉桿決定收入怎麼分。記下薪水後，基金會自動放入。
- 旅遊、娛樂等分類可以交給基金付，不佔每月預算，沒用完會累積。
- 緊急預備金顯示能撐幾個月，只用平常的花費計算。
- 願望清單可拖曳順序，並估計什麼時候買得起。
- 里程碑可以自己訂，達成時有慶祝畫面。

**投資與薪資**
- 記錄股票與 ETF 的買賣，查看損益、股息和資產分布。
- 按下「更新股價」才會抓取台股收盤價，平常不連網。
- 每年平均月薪的成長。

**資料是你的**
- 匯入 CSV：先預覽、檢查錯誤列，重複的檔案會提醒。
- 固定存檔：每天、每週或每月存到你選的資料夾，可加密。
- 還原前先看差異，並自動留下可以回去的復原點。
- 匯出 CSV、PDF 和收支流向圖。

**其他**
- 淺色與深色模式、隱藏金額、App 鎖、桌面小工具。

完整清單見[功能清單](docs/FEATURES.md)，接下來要做的事見[路線圖](docs/ROADMAP.md)。

## 安全與私隱

- 只有按下「更新股價」時會連網，下載證交所與櫃買中心的公開清單，不送出持股或帳務。沒有廣告、追蹤或帳號。
- 不在背景執行。備份只在你打開 App 時檢查，加到桌面的小工具每三小時更新一次。
- 自動清理只刪除 App 自己產生的舊備份，最新一份永遠保留。
- 帳本不會進入 Android 的雲端備份。換手機時請用 App 的備份與還原。

細節與尚未驗證的項目見[安全](docs/SECURITY.md)和[威脅模型](docs/THREAT_MODEL.md)。

## 安裝

目前沒有上架，需要自行建置。先準備 Flutter 和 Android SDK，再執行：

```sh
git clone -b astra-ledger https://github.com/5000user5000/oinkoin.git
cd oinkoin
flutter pub get --enforce-lockfile
flutter build apk --debug --flavor dev --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-dev-debug.apk
```

工具版本、簽章與常見問題見[建置說明](docs/BUILD.md)。

## 開發文件

- [設計與實作說明](docs/DESIGN.md)：為什麼這樣設計、怎麼做的
- [架構](docs/ARCHITECTURE.md) · [資料庫](docs/DATABASE.md) · [財務規則](docs/FINANCIAL_RULES.md) · [技術決策](docs/DECISIONS.md)
- [匯入匯出](docs/IMPORT_EXPORT.md) · [備份](docs/BACKUP.md) · [復原](docs/RECOVERY.md) · [測試](docs/TESTING.md)
- [變更紀錄](CHANGELOG.md) · [開發指引](AGENTS.md)

## 來源與授權

Astra Ledger 改作自 [Oinkoin](https://github.com/emavgl/oinkoin)，原作者為 [emavgl](https://github.com/emavgl) 與[貢獻者](CONTRIBUTORS)。感謝他們打下的基礎，各語言的翻譯也來自 Oinkoin 社群。

本專案是獨立的改作版本，與 Oinkoin 官方無關，問題請不要回報到上游。兩者都以 [GNU GPL v3](LICENSE) 授權，散布修改版時需要一併提供原始碼並沿用相同授權。

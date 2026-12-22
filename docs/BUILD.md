# Android 本機建置

## 基線要求

- Apple Silicon macOS 可用 VS Code 和 Android 命令列工具。準備 Flutter SDK、相容 Dart、ARM64 JDK 17、Android SDK Platform 36、Build Tools 36、Platform Tools（ADB），並依 Flutter 所提供的 `flutter.ndkVersion` 安裝 NDK。Gradle 的 Android `minSdkVersion` 取自 Flutter，`compileSdk` 與 `targetSdk` 均為 36。實際 APK 的最低版本和 ABI 依合併後清單確認。
- [pubspec.yaml](../pubspec.yaml) 的 Dart 條件為 `>=3.13.0 <4.0.0`，[pubspec.lock](../pubspec.lock) 要求 Flutter `>=3.44.0`。Git 記錄的 Flutter 子模組提交為 `493b58a7f990b9f69491a0116208c713946ece77`，CI 會再切到 stable 並更新。重現建置時記錄 `flutter --version`、Java 及相依鎖定檔，Flutter commit 本機未驗證。
- Android Gradle Plugin **9.1.1**、Gradle wrapper 設定 **9.3.1**、Kotlin plugin **2.4.0**。checkout 未追蹤 Android wrapper 啟動腳本與 JAR，請先用 Flutter CLI 走正式建置入口；如果 Flutter bootstrap 後仍缺 wrapper 檔，向同版 SDK 或上游建置流程核對，避免把 Appium 的 wrapper 當成 Android 主專案 Gradle。 [AGP 相容表](https://developer.android.com/build/releases/agp-9-1-0-release-notes)

## 開發與實機驗證

```sh
flutter --version
flutter doctor -v
flutter doctor --android-licenses
flutter pub get --enforce-lockfile
flutter analyze
flutter test
adb devices -l
flutter build apk --debug --flavor dev --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-dev-debug.apk
```

第一次在 vivo 測試使用空白帳本與合成 CSV。ADB 裝置確認須在手機上完成。IDE 可設定 Flutter SDK，建置由 Flutter CLI 管理 SDK 路徑與 Android local.properties。參考 [Flutter 的 Android 發布指南](https://docs.flutter.dev/deployment/android)。

### Windows

套件快取在 C 槽、專案在其他磁碟時，Kotlin 的增量快取會因路徑不同而失敗（`Could not close incremental caches`）。[gradle.properties](../android/gradle.properties) 已關閉它。

### 展示資料

[demo_data.py](../scripts/demo_data.py) 會在空白資料庫產生虛構交易，供截圖與手動測試。已有交易的資料庫會被拒絕，不會改動。

## Flavor 與簽章

| Flavor | App ID | 使用情境 |
| --- | --- | --- |
| `dev` | `com.github.emavgl.piggybank.dev.pro` | 本機 debug，可與官方版本並存。 |
| `free` | `com.github.emavgl.piggybank` | 一般版。 |
| `pro`、`fdroid` | `com.github.emavgl.piggybankpro` | 共用 ID，移除 Google Play 付款權限。 |
| `alpha` | `com.github.emavgl.piggybank.alpha.pro` | Alpha ID，圖示底色不同，移除 Google Play 付款權限。 |

Release 按 [Gradle 設定](../android/app/build.gradle) 從本機 `android/key.properties` 讀取 `storeFile`、`storePassword`、`keyAlias`、`keyPassword`。金鑰與密碼保存在本機、妥善備份。正式自用 App ID 另行確定，後續更新需保留簽章金鑰。使用相應 flavor 建出簽章版後，用 SDK 的 `apksigner verify --verbose --print-certs` 和 `apkanalyzer manifest permissions` 驗證，再用 ADB 安裝已核對的 APK。 [Android 簽章](https://developer.android.com/studio/publish/app-signing)

簽章資料備妥後，可先以現有的 `dev` ID 驗證 release 建置與簽章。

```sh
flutter build apk --release --flavor dev --target-platform android-arm64
apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-dev-release.apk
apkanalyzer manifest permissions build/app/outputs/flutter-apk/app-dev-release.apk
```

Alpha、Pro 與 F-Droid 發布流程使用替代 manifest／lock pair。修改依賴時依 [CLAUDE.md](../CLAUDE.md) 一起更新 `pubspec.yaml.fdroid`、`pubspec.lock.fdroid`。禁止把本機簽章檔或私人匯出放到 CI。Phase 0 沒有變更原本 flavor、簽章和版本。

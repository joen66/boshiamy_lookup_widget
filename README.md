# 無蝦米查碼 (BoshiamyLookup)

輕量原生 macOS 狀態列常駐無蝦米查碼工具（Swift / SwiftUI），隨時按下快捷鍵即可輸入中文字查詢無蝦米建議字碼，並支援全螢幕疊加顯示與輸入法自動切換。

A lightweight native macOS menu bar utility for looking up Boshiamy (無蝦米) input codes from your own `.cin`, Rime `.dict.yaml`, or `.txt` code tables.

## 主要功能 / Features

- **狀態列常駐＋全螢幕浮動視窗**：以原生浮動 `NSPanel`（`.canJoinAllSpaces` + `.fullScreenAuxiliary`）實作，一般桌面會貼齊狀態列「蝦」圖示彈出，全螢幕模式下按下快捷鍵則如 Spotlight 般直接浮出於全螢幕畫面上方，不切換工作空間。
- **全域快捷鍵喚出**：預設 `⌘⇧B`（基於 Carbon `RegisterEventHotKey`，無需輔助使用權限），支援在偏好設定中切換 `⌥Space`、`⌃⌥B`、`⌘⌥L` 或自訂錄製快捷鍵。
- **自動切換注音輸入法**：開啟查碼視窗時自動記住原本的輸入法（例如 OpenVanilla 無蝦米或 ABC）並切換成注音方便輸入生字，離開或關閉視窗時自動切回原本輸入法（可在設定中調整或關閉）。
- **建議字碼智慧排序**：優先標示最短且空白直出（免選字）的建議字碼，同時列出完整標準拆碼、V/R/S/F 免選碼與需選字順位（如 `選2`）；按 `Enter` 或點擊任一字碼即可複製。
- **單字、多字與反查通吃**：支援單字詳解、一次貼上多字批次拆碼、以及輸入英文字碼（如 `vf`、`cox`）反查候選字。
- **多格式字碼表匯入與離線快取**：
  - 支援拖曳或匯入 `.cin`（OpenVanilla / gcin）、Rime `.dict.yaml`、Fcitx/IBus `.txt` 字碼表。
  - 支援自動偵測本機 OpenVanilla／Rime 目錄中的字表，也支援填入自訂線上 `.cin` 網址並自動離線快取。
  - 字碼表僅存放於本機 `~/Library/Application Support/BoshiamyLookup/`，不會進入版本控制。

## 編譯與打包 / Build & Run

需求：macOS 13+ 與 Xcode / Swift Command Line Tools。

```bash
# 執行核心單元測試
swift test

# 編譯 Release 執行檔並打包 dist/BoshiamyLookup.app
./scripts/build_app.sh

# 打包可安裝的 .dmg（內含 Applications 捷徑，加上 UNIVERSAL=1 可建置雙架構）
VERSION=1.0.0 UNIVERSAL=1 ./scripts/build_dmg.sh

# 啟動應用程式
open dist/BoshiamyLookup.app
```

### GitHub Actions 自動建置與發佈 DMG

- 每次 push 或 PR 到 `main` 時，`.github/workflows/ci.yml` 會自動在 `macos-15` 執行 `swift test` 與 `.app` 建置驗證。
- 推送版本標籤（例如 `git tag v1.0.0 && git push origin v1.0.0`）或在 GitHub Actions 頁面手動觸發 **Release DMG**，會自動建置通用二進位（Apple Silicon + Intel）`.dmg` 與 `.sha256`，並發佈至 GitHub Releases。

若要常駐使用並開啟「登入 macOS 時自動啟動」，可將 `dist/BoshiamyLookup.app` 複製到 `/Applications` 後啟動，或直接加入「系統設定 → 一般 → 登入項目」。

## 首次使用匯入字碼表 / Providing Your Code Table

本專案**不包含**任何無蝦米字碼表檔案。首次啟動後請透過以下任一方式載入你合法擁有的字碼表：

1. 直接將 `.cin` / `.dict.yaml` / `.txt` 檔案拖曳到查碼視窗中。
2. 點擊「匯入本機 `.cin`…」或「偵測本機輸入法」（自動掃描 OpenVanilla／Rime 目錄）。
3. 在「偏好設定」中輸入你自己的線上 `.cin` 網址並下載快取。

## 免責與版權聲明 / Disclaimer

- 本工具為非官方開源輔助軟體，採 MIT License 授權。
- 「嘸蝦米／Boshiamy」為行易有限公司（Boshiamy Inc.）之註冊商標與專有輸入法產品。本儲存庫不含任何專有字碼表資料，請使用者自行使用合法授權之字碼表檔案。

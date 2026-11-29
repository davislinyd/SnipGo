# SnipGo

原生 macOS 截圖工具。按快捷鍵就直接截圖，原圖立刻進剪貼簿；之後的操作全部是選用的。

介紹頁：<https://davislinyd.github.io/SnipGo/>

## 下載安裝

從 [Releases](https://github.com/davislinyd/SnipGo/releases/latest) 下載 `SnipGo.dmg`（Developer ID 簽章並經 Apple 公證），打開後把 SnipGo 拖到「應用程式」。需要 macOS 26 以上。首次啟動的授權步驟見下方「建置與安裝」最後兩段。

之後的版本不必再下載：SnipGo 每天自動檢查一次，有新版時詢問是否安裝，按「安裝更新項目」即下載、替換並重新啟動；也可從選單列的「檢查更新…」立即檢查。剛啟動或電腦閒置時直接跳出詢問視窗；其他時候不打斷工作，改在選單列圖示右上角加一個點，選單出現「安裝新版本 x.y.z…」。1.0.0 沒有這個功能，需手動安裝一次新版。

## 自行建置：需求

- macOS 26 以上
- Xcode、[XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Apple Development 簽章身分（固定身分才能讓螢幕錄製權限在重新建置後保留）；同一台 Mac 也裝官方發版時，在 `Signing.local.xcconfig` 加 `CODE_SIGN_IDENTITY = Developer ID Application`，否則兩種簽章會互相蓋掉權限

## 建置與安裝

建立 `Config/Signing.local.xcconfig`（不入版控）：

```
DEVELOPMENT_TEAM = <你的 Team ID>
```

建置 Release：

```sh
xcodegen generate
xcodebuild -project SnipGo.xcodeproj -scheme SnipGo -configuration Release -derivedDataPath build build
```

安裝到「應用程式」（先結束執行中的 SnipGo）：

```sh
ditto build/Build/Products/Release/SnipGo.app /Applications/SnipGo.app
open /Applications/SnipGo.app
```

版本號在 `project.yml` 的 `MARKETING_VERSION` 手動調整；建置號（commit 數）與 commit 雜湊在建置時由 git 自動寫入，有未提交的修改時加上 `-dirty`。選單列選單底部顯示例如 `SnipGo 0.1.0 (5 · d035848)`。

首次啟動依提示到「系統設定 → 隱私權與安全性 → 螢幕與系統錄音」允許 SnipGo，然後重新啟動它。

SnipGo 只出現在選單列，不會自動開機啟動；需要的話在「系統設定 → 一般 → 登入項目」加入。

## 使用

| 快捷鍵 | 行為 |
|---|---|
| `⌘⇧2` | 畫面定格。拖曳＝區域；單擊＝視窗；`Esc` 或右鍵＝取消 |
| `⌘⇧1` | 立即擷取游標所在螢幕 |

框選時按住 `⌥` 顯示像素放大鏡與游標的像素座標，拖曳中會框出實際擷取的像素，方便對準邊界。

兩組快捷鍵可在選單列的「快捷鍵設定…」修改（SnipGo 執行中再次開啟 App 也會打開這個視窗）：點一列後按下新的組合，須含 `⌘` 或 `⌃`，`Esc` 取消；「還原預設」回到上表。

要改用系統截圖的組合（例如 `⌘⇧3`／`⌘⇧4`）取代系統截圖：先到「系統設定 → 鍵盤 → 鍵盤快速鍵… → 截圖」取消勾選對應項目，再回到 SnipGo 錄製。系統快捷鍵仍啟用時，設定視窗與選單會提示衝突。

截圖後原圖已在剪貼簿。螢幕右下角的縮圖卡片 6 秒後自動消失（游標停在上面時暫停）。卡片不搶焦點，快捷鍵只在卡片顯示期間有效（這段時間其他 App 收不到這些按鍵）：

| 按鈕 | 快捷鍵 | 行為 |
|---|---|---|
| 100%／75%／50% | `⌥1`／`⌥2`／`⌥3` | 以該比例重新複製 |
| PNG／JPG | `⌥P`／`⌥J` | 以該格式重新複製 |
| 存檔 | `⌥S` | 寫入 `~/Pictures/SnipGo/`（選單列可改資料夾） |
| 標註 | `⌥A` | 在截圖原位標註，見下節 |
| OCR | `⌥O` | 辨識繁中與英文並複製文字；有馬賽克時辨識遮蔽後的影像 |
| 暫存 | `⌥K` | 留下這張（含標註），之後的截圖標註時可貼上當子畫面；只留一張 |
| ✕ | `⌥W` | 關閉卡片；也可在卡片上按住右鍵往右拖，或兩指往右滑 |
| 編輯文字 | `⌥E` | 辨識成功後出現在狀態列；開視窗修改文字，`⌘Return` 或「複製」覆寫剪貼簿，`⌘W`、「取消」放棄（`Esc` 有修改時按兩次） |

## 標註

工具：選取、箭頭、直線、框線、螢光筆、聚光燈、編號章、文字、表情、馬賽克。每個標註是一個圖層。

| 操作 | 行為 |
|---|---|
| 單擊既有標註 | 選取；可移動、改形狀、改樣式 |
| 拖已選取的線身 | 長出節點掰彎；雙擊節點刪除 |
| 右鍵拖曳、`⌘`＋拖曳標註 | 直接移動（不必先選取） |
| 移動標註或群組 | 自動對齊其他標註與畫布的邊、中線，並顯示虛線；拖曳中按住 `⌃` 暫時不對齊 |
| 畫線、拖節點時按住 `Shift` | 角度固定在 15° 倍數 |
| 螢光筆按住 `Shift` | 畫直線，角度固定在 15° 倍數 |
| `⇧Return`（輸入文字中） | 換行 |
| 雙擊文字 | 修改內容 |
| 圖層清單 | 點選、拖曳改順序、眼睛圖示顯示／隱藏、✕ 刪除；筆盒的圖層按鈕可開關 |
| 群組 | 畫布上 Shift＋點擊標註逐一加入群組，Shift＋點已選群組的成員則移出；或在圖層清單把一列拖到另一列中央組成群組，拖到群組外移出。點選或拖曳任一成員即整組選取、移動；選取群組後在虛線外框內按住即可拖動，不分工具；再點一下某個成員則單獨選取它 |
| 貼圖按鈕、`⌘V` | 貼上暫存的截圖當子畫面；拖四角等比縮放 |
| 交換底圖（選取貼圖時） | 貼圖變成底圖，原底圖連同標註變成子畫面 |
| `Delete` | 刪除選取的標註 |
| `⌘Z`／`⌘⇧Z` | 復原／重做 |
| 捏合、`⌘`＋捲動、`⌘=`／`⌘-` | 縮放（預設大小～800%）；放大後捲動、空白鍵＋拖曳或中鍵拖曳平移，`⌘0` 回到預設 |
| `Return`、`⌘C`、✓ | 完成並複製 |
| `⌘W`、✕ | 放棄 |
| `Esc` | 取消文字輸入 → 取消選取 → 放棄（有修改時按兩次） |

標註中按截圖快捷鍵不會動作。

## 字型

像素介面使用 [俐方體11號](https://github.com/ACh-K/Cubic-11)（SIL Open Font License 1.1，見 `App/Fonts/Cubic_11-OFL.txt`）。

## 注意

- 原圖在標註前就已進剪貼簿，剪貼簿管理器或通用剪貼板可能留有未遮蔽版本。
- 馬賽克不保證不可還原，大字遮蔽後仍可能辨認；敏感內容貼出前請目視確認。
- 貼到瀏覽器或 Electron App 時，JPG 剪貼簿會被轉成 PNG；要上傳 JPEG 檔請用「存檔」。

其他限制見 [開發規格](docs/DEVELOPMENT_SPEC.md) 第 13 節。

## 授權

雙授權，任選其一（全文見 [LICENSE.md](LICENSE.md)）：

- [PolyForm Noncommercial 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0/)：個人、學習、研究、非營利組織可自由使用、修改、散布。
- [PolyForm Internal Use 1.0.0](https://polyformproject.org/licenses/internal-use/1.0.0/)：任何公司（含營利公司）可內部使用與修改，但不得對外散布。

兩者都不允許販售或作為營利產品、付費服務的一部分。散布或二次開發時，必須保留授權條款與 `Required Notice: Copyright Davis Lin (https://github.com/davislinyd/SnipGo)`。

## 開發

```
Core/    純邏輯 Swift package（座標、輸出管線、標註繪製、OCR 組字）
App/     AppKit／SwiftUI App
Tools/   黑箱回歸測試、發版腳本
docs/    開發規格與介紹頁（GitHub Pages，main 的 /docs）
```

```sh
swift test --package-path Core
xcodegen generate
xcodebuild -project SnipGo.xcodeproj -scheme SnipGo -configuration Debug -derivedDataPath build build
Tools/uitest/run.sh
```

黑箱測試會控制滑鼠鍵盤約 6 分鐘，終端機需要輔助使用與螢幕錄製權限；執行時請勿操作，並關閉浮在最上層的通知或工具視窗。資源用量與物件釋放另行指定，見 `Tools/uitest/run.sh` 開頭說明。

### 發版

需要 Developer ID Application 憑證（在鑰匙圈）、一次性建立的公證憑證，以及 Sparkle 更新簽章私鑰（已用 `generate_keys` 存在發版機的鑰匙圈，公鑰在 `App/Info.plist`）：

```sh
xcrun notarytool store-credentials snipgo-notary --key <AuthKey.p8> --key-id <Key ID> --issuer <Issuer ID>
```

私鑰遺失就無法再發出使用者能自動安裝的更新，請備份（`generate_keys` 在 `build/SourcePackages/artifacts/sparkle/Sparkle/bin/`，解析套件後才有）：

```sh
generate_keys -x sparkle-private-key   # 匯出；換機時 generate_keys -f sparkle-private-key 匯入
```

先改 `project.yml` 的 `MARKETING_VERSION` 並 commit，工作樹乾淨時執行：

```sh
Tools/release.sh
git tag v<版本> && git push origin v<版本>
gh release create v<版本> build/release/SnipGo.dmg build/release/SnipGo.dmg.sha256 build/release/appcast.xml
```

`Tools/release.sh` 建置 Release、以 Developer ID 簽章（Hardened Runtime、時間戳，含 Sparkle 內嵌元件）、製作 DMG、送 Apple 公證並 staple，再以 EdDSA 簽 DMG 產生 `appcast.xml`，產物在 `build/release/`。App 讀最新 Release 的 `appcast.xml`，所以它必須和 DMG 一起上傳。公證 profile 名稱可用 `NOTARY_PROFILE` 覆寫。

# SnipGo

自用的原生 macOS 截圖工具。按快捷鍵就直接截圖，原圖立刻進剪貼簿；之後的操作全部是選用的。

## 需求

- macOS 26 以上
- Xcode、[XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Apple Development 簽章身分（固定身分才能讓螢幕錄製權限在重新建置後保留）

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

首次啟動依提示到「系統設定 → 隱私權與安全性 → 螢幕與系統錄音」允許 SnipGo，然後重新啟動它。

SnipGo 只出現在選單列，不會自動開機啟動；需要的話在「系統設定 → 一般 → 登入項目」加入。

## 使用

| 快捷鍵 | 行為 |
|---|---|
| `⌘⇧2` | 畫面定格。拖曳＝區域；單擊＝視窗；`Esc` 或右鍵＝取消 |
| `⌘⇧1` | 立即擷取游標所在螢幕 |

截圖後原圖已在剪貼簿。游標旁的面板 6 秒後自動消失：

| 按鈕 | 行為 |
|---|---|
| 100%／75%／50% | 以該比例重新複製 |
| PNG／JPG | 以該格式重新複製 |
| 存檔 | 寫入 `~/Pictures/SnipGo/`（選單列可改資料夾） |
| 標註 | 箭頭、框線、文字、馬賽克；`Return` 或 `⌘C` 完成，`⌘W` 放棄 |
| OCR | 辨識繁中與英文並複製文字；有馬賽克時辨識遮蔽後的影像 |

## 注意

- 原圖在標註前就已進剪貼簿，剪貼簿管理器或通用剪貼板可能留有未遮蔽版本。
- 馬賽克不保證不可還原，大字遮蔽後仍可能辨認；敏感內容貼出前請目視確認。
- 貼到瀏覽器或 Electron App 時，JPG 剪貼簿會被轉成 PNG；要上傳 JPEG 檔請用「存檔」。

其他限制見 [開發規格](docs/DEVELOPMENT_SPEC.md) 第 13 節。

## 開發

```
Core/    純邏輯 Swift package（座標、輸出管線、標註繪製、OCR 組字）
App/     AppKit／SwiftUI App
Tools/   黑箱回歸測試
```

```sh
swift test --package-path Core
xcodegen generate
xcodebuild -project SnipGo.xcodeproj -scheme SnipGo -configuration Debug -derivedDataPath build build
Tools/uitest/run.sh
```

黑箱測試會控制滑鼠鍵盤約 3 分鐘，終端機需要輔助使用與螢幕錄製權限；執行時請勿操作，並關閉浮在最上層的通知或工具視窗。資源用量與物件釋放另行指定，見 `Tools/uitest/run.sh` 開頭說明。

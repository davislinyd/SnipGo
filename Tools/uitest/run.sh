#!/bin/sh
# 黑箱回歸測試：會控制滑鼠鍵盤約 6 分鐘。終端機需要輔助使用與螢幕錄製權限。
# 用法：run.sh [項目…]，例如 run.sh window ocr；項目名稱見 main.swift 的 tests。
# 資源用量另行指定：run.sh idle memory idle-after（約 7 分鐘）。CONFIG=Release 測 Release 建置。
# run.sh heap 檢查物件是否釋放（僅 Debug 建置）；run.sh gallery 擷取各畫面供目視檢查。
# DIAL_SECONDS 指定縮圖卡片停留秒數（預設 6），例如 DIAL_SECONDS=2 run.sh lifetime。
# APP_ARGS 可附加啟動參數，例如 "-NSRequiresAquaSystemAppearance YES" 強制淺色。
set -u
cd "$(dirname "$0")/../.." || exit 1
APP="$PWD/build/Build/Products/${CONFIG:-Debug}/SnipGo.app"
OUT="$PWD/build/uitest/$(date +%Y%m%d-%H%M%S)"
[ -d "$APP" ] || { echo "請先建置 SnipGo"; exit 1; }
mkdir -p "$OUT/saved 資料夾"
swiftc -swift-version 5 -suppress-warnings Tools/uitest/main.swift -o "$OUT/uitest" || exit 1

ready() {
    pid=$(pgrep -nx SnipGo) || return 1
    /usr/bin/log show --last 2m --style compact --predicate 'subsystem == "local.snipgo.app"' \
        | grep -q "SnipGo\[$pid:.*launch:"
}
# 剛建置的 App 首次啟動可能超過 10 秒，等到寫出啟動 log 為止。
restart() {
    pkill -x SnipGo
    while pgrep -qx SnipGo; do sleep 0.2; done
    open "$APP" "$@"
    tries=0
    until ready; do
        tries=$((tries + 1))
        [ "$tries" -le 30 ] || { echo "SnipGo 未啟動"; return 1; }
        sleep 1
    done
    sleep 1
}
# 以啟動參數指定存檔資料夾、卡片停留時間與介面語言（測試以中文標題找按鈕），不改動使用者偏好設定。
restart --args -saveFolder "$OUT/saved 資料夾" -dialSeconds "${DIAL_SECONDS:-6}" -AppleLanguages '(zh-Hant)' ${APP_ARGS:-} || exit 1
"$OUT/uitest" "$OUT" "$@"
status=$?
restart
echo "輸出：$OUT"
exit $status

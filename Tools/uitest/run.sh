#!/bin/sh
# 黑箱回歸測試：會控制滑鼠鍵盤，全部項目約 9 分鐘。終端機需要輔助使用與螢幕錄製權限。
# 用法：
#   run.sh changed [基準]  開發中用：只跑與變更有關的項目（預設與 origin/main 比，含未提交的修改）
#   run.sh failed          只重跑上一次失敗與沒跑到的項目
#   run.sh [項目…]         指定項目，例如 run.sh window ocr；項目名稱見 main.swift 的 tests
#   run.sh                 全部，發版前以 CONFIG=Release 跑一次
# DRY_RUN=1 只列出會跑哪些項目。
# 資源用量另行指定：run.sh idle memory idle-after（約 7 分鐘）。CONFIG=Release 測 Release 建置。
# run.sh heap 檢查物件是否釋放（僅 Debug 建置）；run.sh gallery 擷取各畫面供目視檢查。
# run.sh permission-guide 檢查權限導引與重新啟動（會重新啟動 SnipGo，只能單獨或放最後指定）。
# DIAL_SECONDS 指定縮圖卡片停留秒數（預設 6），例如 DIAL_SECONDS=2 run.sh lifetime。
# APP_ARGS 可附加啟動參數，例如 "-NSRequiresAquaSystemAppearance YES" 強制淺色。
set -u
cd "$(dirname "$0")/../.." || exit 1
APP="$PWD/build/Build/Products/${CONFIG:-Debug}/SnipGo.app"
OUT="$PWD/build/uitest/$(date +%Y%m%d-%H%M%S)"

EDITOR_TESTS="annotate option-s option-keys redaction annotate-full zoom stage tools edit drag-move align shift multiline text-style layers groups lock group-move group-shift pip crop"
OVERLAY_TESTS="overlay loupe window fullscreen corners menu space space-key"
DIAL_TESTS="dial save lifetime dial-keys ocr-behaviour"
RECORD_TESTS="record-toggle record-mp4 record-gif record-cancel record-sharp"
# 變更的檔案 → 要跑的項目；對不到的程式碼一律跑全部，寧可多跑。
tests_for() {
    case "$1" in
        docs/*|*.md|.gitignore|Core/Tests/*|Core/Package.swift|Tools/make-icon.swift|Tools/release.sh) ;;
        Tools/uitest/*) echo "注意：$1 有修改，受影響的項目請另外指定" >&2 ;;
        App/Settings/*|App/Services/AppLanguage.swift) echo shortcuts ;;
        App/Capture/PermissionGate.swift|App/Capture/PermissionGuide.swift|App/Services/Relaunch.swift) echo shortcuts permission-guide ;;
        App/SnipGoApp.swift|App/Services/Updater.swift) echo menubar shortcuts ;;
        App/HotKey/*|*/Shortcut.swift) echo shortcuts dial-keys overlay ;;
        App/Services/FileSaver.swift|*/FileNaming.swift) echo save shortcuts record-mp4 record-gif ;;
        App/Services/AppFocus.swift) echo annotate ocr-edit shortcuts ;;
        App/TextEditor/*) echo ocr-edit ;;
        App/Services/EditingShortcuts.swift) echo ocr-edit multiline text-style ;;
        App/Services/TextRecognizer.swift|*/OCRTextAssembler.swift) echo ocr ocr-behaviour redaction ;;
        App/SpeedDial/*) echo "$DIAL_TESTS $RECORD_TESTS" ;;
        App/Recording/*|*/Recording.swift) echo "$RECORD_TESTS" ;;
        App/CaptureSession.swift|App/Services/ClipboardWriter.swift|App/Services/BackgroundEncoding.swift|*/Encoder.swift|*/EditRecipe.swift)
            echo "$DIAL_TESTS annotate pip crop record-mp4" ;;
        App/Overlay/*|App/Capture/ScreenCaptureService.swift|*/WindowHitTest.swift) echo "$OVERLAY_TESTS $RECORD_TESTS" ;;
        App/Editor/LayerPanel.swift) echo layers groups lock group-move group-shift ;;
        App/Editor/ToolDock.swift|App/Editor/PenView.swift|App/Editor/PixelArt.swift|App/Fonts/*) echo tools text-style stage annotate crop ;;
        App/Editor/StageView.swift) echo stage zoom annotate-full ;;
        App/Editor/*|*/Annotation.swift|*/AnnotationGeometry.swift|*/CanvasCornerRadii.swift|*/CropGeometry.swift|*/Renderer.swift) echo "$EDITOR_TESTS" ;;
        */Geometry.swift) echo "$OVERLAY_TESTS $EDITOR_TESTS lifetime" ;;
        App/CaptureCoordinator.swift) echo "$OVERLAY_TESTS $RECORD_TESTS annotate pip crop ocr-edit lifetime shortcuts" ;;
        App/Localizable.xcstrings|App/Assets.xcassets/*|App/Info.plist|App/Log.swift|Config/*|project.yml) echo overlay dial shortcuts ;;
        *) echo ALL ;;
    esac
}
case "${1:-}" in
    changed)
        # rev-parse 失敗（例如沒有 origin）時不能當成沒有變更。
        base=$(git merge-base "${2:-origin/main}" HEAD) || exit 1
        files=$( { git diff --name-only --no-renames "$base"; git ls-files --others --exclude-standard; } | sort -u)
        names=$(echo "$files" | while IFS= read -r f; do [ -z "$f" ] || tests_for "$f"; done | tr ' ' '\n' | sort -u)
        if [ -z "$names" ]; then echo "沒有需要黑箱測試的變更"; exit 0; fi
        case "$names" in *ALL*) set -- ;; *) set -- $names ;; esac ;;
    failed)
        last=$(ls -t build/uitest/*/unfinished.txt 2>/dev/null | head -1)
        [ -n "$last" ] || { echo "沒有上一次的測試紀錄"; exit 1; }
        [ -s "$last" ] || { echo "上一次全部通過"; exit 0; }
        set -- $(cat "$last") ;;
esac
echo "測試項目：${*:-全部}"
[ -z "${DRY_RUN:-}" ] || exit 0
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

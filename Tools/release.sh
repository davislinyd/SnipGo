#!/bin/sh
# 建置 Release、以 Developer ID 簽章、製作 DMG、送 Apple 公證並 staple、產生 Sparkle 更新清單。產物在 build/release/。
# 需要：鑰匙圈中的 Developer ID Application 憑證、Sparkle EdDSA 私鑰（generate_keys 產生，公鑰在 App/Info.plist），以及
#   xcrun notarytool store-credentials snipgo-notary --key <AuthKey.p8> --key-id <ID> --issuer <Issuer>
# NOTARY_PROFILE 可覆寫 profile 名稱。
# Sparkle 私鑰遺失就無法再發出可自動安裝的更新，請備份：generate_keys -x sparkle-private-key（換機時 -f 匯入）；
#   generate_keys 在 build/SourcePackages/artifacts/sparkle/Sparkle/bin/，解析套件後才有。
# 流程：先改 project.yml 的 MARKETING_VERSION 並 commit，執行本腳本，然後
#   git tag v<版本> && git push origin v<版本>
#   gh release create v<版本> build/release/SnipGo.dmg build/release/SnipGo.dmg.sha256 build/release/appcast.xml
# App 讀最新 Release 的 appcast.xml，所以它必須和 DMG 一起上傳。
set -eu
cd "$(dirname "$0")/.."
PROFILE="${NOTARY_PROFILE:-snipgo-notary}"
OUT="$PWD/build/release"
APP="$OUT/Build/Products/Release/SnipGo.app"
DMG="$OUT/SnipGo.dmg"

# 有未提交的修改時 App 會蓋上 -dirty，不能發版。
[ -z "$(git status --porcelain)" ] || { echo "工作樹有未提交的修改"; exit 1; }
VERSION=$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
echo "SnipGo $VERSION ($(git rev-parse --short HEAD))"

rm -rf "$OUT"
xcodegen generate --quiet
xcodebuild -project SnipGo.xcodeproj -scheme SnipGo -configuration Release -derivedDataPath "$OUT" \
    -destination 'generic/platform=macOS' \
    CODE_SIGN_IDENTITY="Developer ID Application" OTHER_CODE_SIGN_FLAGS=--timestamp -quiet build

# Sparkle 內嵌的 helper 是 ad-hoc 簽章，公證會拒絕；依 Sparkle 文件由內而外以 Developer ID 重簽，最後重簽 App。
IDENTITY=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application:.*\)/\1/p')
[ -n "$IDENTITY" ] || { echo "不是 Developer ID 簽章"; exit 1; }
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
sign() { codesign -f -s "$IDENTITY" -o runtime --timestamp "$@"; }
sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign --preserve-metadata=entitlements "$APP"

codesign --verify --deep --strict "$APP"
for code in "$SPARKLE" "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"/Versions/B/XPCServices/*.xpc; do
    codesign -dvv "$code" 2>&1 | grep -q "^Authority=Developer ID Application:" || { echo "不是 Developer ID 簽章：$code"; exit 1; }
done
info=$(codesign -dvv "$APP" 2>&1)
echo "$info" | grep -q "^Authority=Developer ID Application:" || { echo "不是 Developer ID 簽章"; exit 1; }
echo "$info" | grep -q "flags=.*runtime" || { echo "缺少 Hardened Runtime"; exit 1; }
echo "$info" | grep -q "^Timestamp=" || { echo "缺少安全時間戳"; exit 1; }
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "$VERSION" ]

STAGE="$OUT/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Snip Go.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Snip Go" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
codesign --timestamp --sign "$IDENTITY" "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -t open --context context:primary-signature -v "$DMG"
(cd "$OUT" && shasum -a 256 SnipGo.dmg > SnipGo.dmg.sha256)

# 更新清單，與 DMG 一起當 Release 附件；App 讀 releases/latest/download/appcast.xml。
# sign_update 用鑰匙圈裡的 EdDSA 私鑰，輸出 sparkle:edSignature="…" length="…"。
SIGNATURE=$("$OUT/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" "$DMG")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")
REPO=https://github.com/davislinyd/SnipGo
cat > "$OUT/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Snip Go</title>
    <item>
      <title>Snip Go $VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$REPO/releases/tag/v$VERSION</sparkle:fullReleaseNotesLink>
      <enclosure url="$REPO/releases/download/v$VERSION/SnipGo.dmg" type="application/octet-stream" $SIGNATURE/>
    </item>
  </channel>
</rss>
EOF
xmllint --noout "$OUT/appcast.xml"
echo "完成：${DMG}、${OUT}/appcast.xml"

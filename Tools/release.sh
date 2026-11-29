#!/bin/sh
# 建置 Release、以 Developer ID 簽章、製作 DMG、送 Apple 公證並 staple。產物在 build/release/。
# 需要：鑰匙圈中的 Developer ID Application 憑證，以及
#   xcrun notarytool store-credentials snipgo-notary --key <AuthKey.p8> --key-id <ID> --issuer <Issuer>
# NOTARY_PROFILE 可覆寫 profile 名稱。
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

codesign --verify --deep --strict "$APP"
info=$(codesign -dvv "$APP" 2>&1)
echo "$info" | grep -q "^Authority=Developer ID Application:" || { echo "不是 Developer ID 簽章"; exit 1; }
echo "$info" | grep -q "flags=.*runtime" || { echo "缺少 Hardened Runtime"; exit 1; }
echo "$info" | grep -q "^Timestamp=" || { echo "缺少安全時間戳"; exit 1; }
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "$VERSION" ]

STAGE="$OUT/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/SnipGo.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname SnipGo -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
IDENTITY=$(echo "$info" | sed -n 's/^Authority=\(Developer ID Application:.*\)/\1/p')
codesign --timestamp --sign "$IDENTITY" "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
spctl -a -t open --context context:primary-signature -v "$DMG"
(cd "$OUT" && shasum -a 256 SnipGo.dmg > SnipGo.dmg.sha256)
echo "完成：$DMG"

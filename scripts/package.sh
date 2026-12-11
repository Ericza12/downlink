#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIG:-release}"
OUTPUT_DIR="${OUTPUT_DIR:-$ROOT/outputs}"

CONFIG="$CONFIG" "$ROOT/scripts/build-app.sh" >/dev/null

APP="$ROOT/build/Downlink.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
    "$APP/Contents/Info.plist")"
NAME="Downlink-$VERSION-Beta"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/downlink-package.XXXXXX")"
DMG_STAGE="$STAGE/dmg"
SOURCE_STAGE="$STAGE/source"

cleanup() {
    rm -rf "$STAGE"
}
trap cleanup EXIT

mkdir -p "$DMG_STAGE" "$SOURCE_STAGE/$NAME" "$OUTPUT_DIR"

# A drag-to-install disk image is the primary artifact for end users.
ditto "$APP" "$DMG_STAGE/Downlink.app"
ln -s /Applications "$DMG_STAGE/Applications"
ditto "$ROOT/BrowserExtension" "$DMG_STAGE/浏览器扩展"
ditto "$ROOT/docs" "$DMG_STAGE/文档"
cp "$ROOT/README.md" "$DMG_STAGE/文档/README.md"
cat > "$DMG_STAGE/安装说明.txt" <<EOF
Downlink $VERSION ($BUILD) Beta

系统要求
- macOS 13 或更高版本
- yt-dlp 与 ffmpeg
  推荐安装：brew install yt-dlp ffmpeg

安装
1. 把 Downlink.app 拖到右侧的 Applications 文件夹。
2. 首次启动如果被 macOS 拦截，请在 Finder 中右键 Downlink.app，选择“打开”。
   如果仍然被拦截，可在确认文件来源可信后执行：
   xattr -dr com.apple.quarantine /Applications/Downlink.app
3. 打开 App 后，在“环境”面板重新检测工具链。

浏览器扩展
- Chrome/Edge/Brave/Arc：打开 chrome://extensions，开启开发者模式，
  加载已解压的扩展程序，选择“浏览器扩展/chrome”。
- Safari：暂时使用“浏览器扩展/safari/bookmarklet.txt”。

发布边界
这是公开测试版，不是 1.0 正式版，也不是 Apple 公证版本。
当前构建使用 ad-hoc 签名，普通用户需要完成上面的 Gatekeeper 绕过步骤。
请只下载你拥有版权或已获得授权的内容。不要用它绕过 DRM、付费墙或地区限制。

更多说明见源码包中的 README.md、docs/RELEASE.md、docs/PRIVACY.md 和 docs/THIRD_PARTY.md。
EOF

DMG="$STAGE/$NAME.dmg"
hdiutil create -quiet -volname "Downlink $VERSION Beta" \
    -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG"
hdiutil verify "$DMG" >/dev/null

# Keep source separately so the installer stays small and easy to understand.
DESTINATION="$SOURCE_STAGE/$NAME"

for ITEM in Sources Tests docs BrowserExtension Support scripts Package.swift README.md .gitignore; do
    if [[ -e "$ROOT/$ITEM" ]]; then
        ditto "$ROOT/$ITEM" "$DESTINATION/$ITEM"
    fi
done

ZIP="$STAGE/$NAME-source.zip"
ditto -c -k --sequesterRsrc --keepParent "$DESTINATION" "$ZIP"
unzip -tq "$ZIP" >/dev/null

cp "$DMG" "$OUTPUT_DIR/$NAME.dmg"
cp "$ZIP" "$OUTPUT_DIR/$NAME-source.zip"

(
    cd "$OUTPUT_DIR"
    shasum -a 256 "$NAME.dmg" "$NAME-source.zip" > SHA256SUMS.txt
)

echo "package: $OUTPUT_DIR/$NAME.dmg"
echo "package: $OUTPUT_DIR/$NAME-source.zip"
echo "checksums: $OUTPUT_DIR/SHA256SUMS.txt"
du -sh "$OUTPUT_DIR/$NAME.dmg" "$OUTPUT_DIR/$NAME-source.zip"
cat "$OUTPUT_DIR/SHA256SUMS.txt"

#!/bin/zsh
set -e

# 脚本所在目录，挪到任何位置都能跑
SCRIPT_DIR="${0:A:h}"
SRC="$SCRIPT_DIR/src"
APP="/Applications/OpenInApp.app"
EXT="$APP/Contents/PlugIns/FinderExt.appex"
EXT_ID="com.gs.OpenInApp.FinderExt"
TARGET="arm64-apple-macos11"

echo "==> 清理旧 build"
killall OpenInApp 2>/dev/null || true
rm -rf "$APP"

echo "==> 组装 bundle 目录结构"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$EXT/Contents/MacOS"

echo "==> 编译宿主 App 二进制"
swiftc "$SRC/HostMain.swift" \
    -o "$APP/Contents/MacOS/OpenInApp" \
    -target "$TARGET" \
    -framework Cocoa

echo "==> 编译 Finder 扩展二进制 (入口 NSExtensionMain)"
swiftc "$SRC/FinderExt.swift" \
    -o "$EXT/Contents/MacOS/FinderExt" \
    -target "$TARGET" \
    -parse-as-library \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain

echo "==> 拷贝 Info.plist"
cp "$SRC/Host-Info.plist" "$APP/Contents/Info.plist"
cp "$SRC/Ext-Info.plist"  "$EXT/Contents/Info.plist"

echo "==> 校验 plist"
plutil -lint "$APP/Contents/Info.plist"
plutil -lint "$EXT/Contents/Info.plist"

echo "==> ad-hoc 自签 + 沙盒授权 (先内层扩展，再外层 App)"
codesign --force --sign - --entitlements "$SRC/FinderExt.entitlements" --timestamp=none "$EXT"
codesign --force --sign - --entitlements "$SRC/FinderExt.entitlements" --timestamp=none "$APP"

echo "==> 验证签名 + 沙盒"
codesign -dv "$APP" 2>&1 | head -3 || true
codesign -d --entitlements - "$EXT" 2>&1 | grep -q app-sandbox && echo "  sandbox: OK"

echo "==> 注册并启用扩展"
LSREG=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister
"$LSREG" -f "$APP"
sleep 1
open "$APP"
sleep 2
pluginkit -e use -i "$EXT_ID" 2>&1 || true
sleep 1

echo "==> 注册状态:"
pluginkit -m -p com.apple.FinderSync 2>&1 | grep "$EXT_ID" && echo "  扩展已启用 (+)" || echo "  !! 未注册，检查沙盒授权"

echo "==> 重启 Finder"
killall Finder 2>/dev/null || true

echo "==> 构建完成: $APP"

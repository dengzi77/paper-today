#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
d=/Applications/Xcode.app/Contents/Developer
if [ ! -d "$d/Platforms/MacOSX.platform" ]; then d="$(xcode-select -p)"; fi
swiftc="$d/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
sdk="$d/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
if [ ! -x "$swiftc" ]; then swiftc="$(xcrun --find swiftc)"; fi
if [ ! -d "$sdk" ]; then sdk="$(xcrun --sdk macosx --show-sdk-path)"; fi
bundle="$PWD/纸上今日.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$PWD/module-cache"
export CLANG_MODULE_CACHE_PATH="$PWD/module-cache"
"$swiftc" -swift-version 5 -parse-as-library -O -sdk "$sdk" -target "$(uname -m)-apple-macos13.0" -module-cache-path "$PWD/module-cache" PaperToday.swift -o "$bundle/Contents/MacOS/PaperToday"
cp Info.plist "$bundle/Contents/Info.plist"
python3 make_icon.py "$bundle/Contents/Resources/PaperToday.icns"
cp Yozai.ttf Yozai-OFL.txt "$bundle/Contents/Resources/"
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
"$bundle/Contents/MacOS/PaperToday" --self-test
/usr/bin/plutil -lint "$bundle/Contents/Info.plist"
echo "Built: $bundle"


#!/bin/bash
set -euo pipefail
compiler=$1
app=$2
tmp=$3
source desktop/macos-version.sh
dir=desktop/finder
ext="$app/Contents/PlugIns/MarkDocXPreview.appex"
mkdir -p "$tmp" "$ext/Contents/MacOS" "$app/Contents/Resources"
clang -fobjc-arc -fapplication-extension -c "$dir/Preview.m" -o "$tmp/Preview.o"
"$compiler" -prod -cc clang -ldflags "$tmp/Preview.o -framework QuickLookUI -framework Quartz -framework UniformTypeIdentifiers -framework AppKit -framework Foundation -Wl,-application_extension" -o "$ext/Contents/MacOS/MarkDocXPreview" "$dir/preview"
cp "$dir/Info.plist" "$ext/Contents/Info.plist"
plutil -insert CFBundleVersion -string "$build_version" "$ext/Contents/Info.plist"
plutil -insert CFBundleShortVersionString -string "$short_version" "$ext/Contents/Info.plist"
codesign --force --sign - --entitlements "$dir/entitlements.plist" "$ext"
swift "$dir/icons.swift" "$tmp"
for icon in MarkdownDocument MDXDocument MDocXDocument; do
  iconutil -c icns "$tmp/$icon.iconset" -o "$app/Contents/Resources/$icon.icns"
done
bash "$dir/thumbnail.sh" "$app" "$tmp" "$compiler"

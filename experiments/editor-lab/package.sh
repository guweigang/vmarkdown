#!/bin/bash
set -eu
base=../brackets-060/MarkDocX.app/Contents
for e in Scintilla CodeEdit;do
 a="Preview/$e Lab.app"; c="$a/Contents"; r="$c/Resources"
 mkdir -p "$r" "$c/MacOS"
 cat > "$c/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$e Lab</string><key>CFBundleIdentifier</key><string>app.markdocx.editorlab.$e</string><key>CFBundleExecutable</key><string>Lab</string>
<key>CFBundlePackageType</key><string>APPL</string><key>NSHighResolutionCapable</key><true/><key>LSMinimumSystemVersion</key><string>15.0</string>
<key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleIconFile</key><string>MarkDocX.icns</string></dict></plist>
PLIST
 cp "$base/MacOS/markdocx-script" "$c/MacOS/"
 cp -R "$base/Resources/plugin-types" "$r/"
 cp "$base/Resources/MarkDocX.icns" ../../examples/plugins/*.*s "$r/"
 if [ "$e" = CodeEdit ];then
   cp .build/out/Products/Release/CodeLab "$c/MacOS/Lab"
   cp -R .build/out/Products/Release/*.bundle "$r/"
 else cp SciLab "$c/MacOS/Lab";fi
 codesign --force -s - "$a"; codesign --verify --deep --strict "$a"
done

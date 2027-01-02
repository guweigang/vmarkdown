#!/bin/bash
set -euo pipefail
app=$1
tmp=$2
dir=desktop/finder
bundle="$app/Contents/PlugIns/MarkDocXThumbnail.appex/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
clang -O2 -fobjc-arc -fapplication-extension -c "$dir/Thumbnail.m" -o "$tmp/Thumbnail.o"
"$3" -prod -cc clang -d finder_thumbnail -ldflags "$tmp/Thumbnail.o -framework AppKit -framework Foundation -framework QuickLookThumbnailing -Wl,-application_extension" -o "$bundle/MacOS/MarkDocXThumbnail" "$dir/preview"
# Inherit the preview provider's document types, minimum OS and exact build.
info="$bundle/Info.plist"
cp "$app/Contents/PlugIns/MarkDocXPreview.appex/Contents/Info.plist" "$info"
plutil -replace CFBundleIdentifier -string app.markdocx.desktop.thumbnail "$info"
plutil -replace CFBundleExecutable -string MarkDocXThumbnail "$info"
for key in CFBundleDisplayName CFBundleName; do
  plutil -replace "$key" -string 'MarkDocX Thumbnail' "$info"
done
plutil -replace NSExtension.NSExtensionPointIdentifier -string com.apple.quicklook.thumbnail "$info"
plutil -replace NSExtension.NSExtensionPrincipalClass -string MDXThumbnail "$info"
for key in QLIsDataBasedPreview QLSupportsSearchableItems; do
  plutil -remove "NSExtension.NSExtensionAttributes.$key" "$info"
done
plutil -insert NSExtension.NSExtensionAttributes.QLThumbnailMinimumDimension -integer 33 "$info"
codesign --force --sign - --entitlements "$dir/entitlements.plist" "$bundle/.."

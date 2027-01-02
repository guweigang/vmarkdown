#!/usr/bin/env bash
set -euo pipefail
[[ $# == 1 && -f "$1" ]] || { echo 'Usage: verify-macos-dmg.sh /path/MarkDocX.dmg' >&2; exit 2; }
source "$(dirname "$0")/macos-version.sh"
cd "$(dirname "$1")"
dmg=$(basename "$1")
[[ "$dmg" == MarkDocX-"$version"-macos-*-adhoc.dmg ]] || { echo 'Failed verify-macos-dmg validation at line' "$LINENO" >&2; exit 1; }
grep -Fxq "$(shasum -a 256 "$dmg")" SHA256SUMS
tmp=$(mktemp -d)
trap 'if [[ -e "$tmp/mounted" ]];then hdiutil detach "$tmp/volume" || exit 1;fi; rm -rf "$tmp"' EXIT
mkdir "$tmp/volume" "$tmp/Applications"
hdiutil attach -nobrowse -readonly -mountpoint "$tmp/volume" "$dmg"
touch "$tmp/mounted"
[[ "$(readlink "$tmp/volume/Applications")" == /Applications && -s "$tmp/volume/安装与发布说明.md" ]] || { echo 'Failed verify-macos-dmg validation at line' "$LINENO" >&2; exit 1; }
app="$tmp/Applications/MarkDocX.app"
ditto "$tmp/volume/MarkDocX.app" "$app"
codesign --verify --deep --strict "$app"
codesign -dv "$app" 2>&1 | grep -x 'Signature=adhoc' >/dev/null
[[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == app.markdocx.desktop ]] || { echo 'Failed verify-macos-dmg validation at line' "$LINENO" >&2; exit 1; }
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$short_version" ]] || { echo 'Failed verify-macos-dmg validation at line' "$LINENO" >&2; exit 1; }
[[ "$(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")" == "$build_version" ]]
grep -Fq "# MarkDocX $version " "$tmp/volume/安装与发布说明.md"
preview="$app/Contents/PlugIns/MarkDocXPreview.appex"
test -x "$preview/Contents/MacOS/MarkDocXPreview"
codesign --verify --strict "$preview"
[[ "$(plutil -extract CFBundleVersion raw "$preview/Contents/Info.plist")" == "$build_version" ]]
thumb="$app/Contents/PlugIns/MarkDocXThumbnail.appex"
test -x "$thumb/Contents/MacOS/MarkDocXThumbnail"
codesign --verify --strict "$thumb"
[[ "$(plutil -extract CFBundleVersion raw "$thumb/Contents/Info.plist")" == "$build_version" ]]
for resource in MarkdownDocument.icns MDXDocument.icns MDocXDocument.icns MarkDocX.icns share/index.html share/client.js document-agent.mjs math.js; do
  test -s "$app/Contents/Resources/$resource"
done
test ! -e "$app/Contents/Resources/Share.device"
echo 'PASS checksum, read-only mount, drag-install layout, bundle identity, signature and resources'

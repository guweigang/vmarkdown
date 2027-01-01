#!/usr/bin/env bash
set -euo pipefail
[[ $# == 2 && "$1" == */MarkDocX.app && -d "$1" ]] || { echo 'Usage: package-macos-adhoc.sh /path/MarkDocX.app output-directory' >&2; exit 2; }
app=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
root=$(cd "$(dirname "$0")/.." && pwd)
expected=$(sed -nE "s/^[[:space:]]*version:[[:space:]]*'([^']+)'.*/\1/p" "$root/v.mod")
[[ "$version" == "$expected" && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Failed package-macos-adhoc validation at line' "$LINENO" >&2; exit 1; }
notes="$root/desktop/RELEASE_${version//./}.md"
grep -Fq "# MarkDocX $version " "$notes"
arch=$(lipo -archs "$app/Contents/MacOS/MarkDocX")
[[ "$arch" == arm64 || "$arch" == x86_64 ]] || { echo 'Failed package-macos-adhoc validation at line' "$LINENO" >&2; exit 1; }
name="MarkDocX-$version-macos-$arch-adhoc"
[[ ! -e "$out/$name.dmg" && ! -e "$out/SHA256SUMS" ]] || { echo 'Failed package-macos-adhoc validation at line' "$LINENO" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/volume"
copy="$tmp/volume/MarkDocX.app"
ditto "$app" "$copy"
for binary in MarkDocX rg markdocx-ai markdocx-semantic markdocx-script; do
  path="$copy/Contents/MacOS/$binary"
  [[ -x "$path" && "$(lipo -archs "$path")" == "$arch" ]] || { echo "Missing or incompatible executable: $binary" >&2; exit 1; }
  otool -L "$path" | awk 'NR>1 && $1 !~ /^\/(usr\/lib|System\/Library)\// {bad=1} END {exit bad}'
  codesign --verify --strict "$path"
done
codesign --verify --deep --strict "$copy"
codesign -dv "$copy" 2>&1 | grep -x 'Signature=adhoc' >/dev/null
cp "$notes" "$tmp/volume/安装与发布说明.md"
ln -s /Applications "$tmp/volume/Applications"
hdiutil create -srcfolder "$tmp/volume" -volname "MarkDocX $version" -format UDZO -fs HFS+ "$tmp/$name.dmg"
hdiutil verify "$tmp/$name.dmg"
(cd "$tmp" && shasum -a 256 "$name.dmg" > SHA256SUMS)
mv "$tmp/$name.dmg" "$tmp/SHA256SUMS" "$out/"

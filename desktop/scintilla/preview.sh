#!/bin/bash
# Build a separate preview from an existing macOS app's resources and helpers.
set -euo pipefail
cd "$(dirname "$0")/../.."
base=${1:?Pass the path to the existing MarkDocX.app}
out="$PWD/dist/studio-sci"
src="$PWD/desktop/scintilla"
mkdir -p "$out"
work="$(mktemp -d "$out/build.XXXXXXXX")"
source desktop/ui-module.sh
prepare_ui_module "${UI_DIR:-$HOME/.vmodules/ui}" "$work/modules"
(cd "$work/modules/ui" && patch -p1 < "$src/ui.patch")
MDX_TEST_FLAG="" MDX_OBJECT="$work/Studio.o" bash "$src/build.sh" "$out"
export MACOSX_DEPLOYMENT_TARGET=15.0
app="$work/MarkDocX Studio Preview.app"
ditto "$base" "$app"
bin="$app/Contents/MacOS/MarkDocX"
"${VEXE:-v}" -prod -d studio_sci -cc clang -path "$work/modules|@vlib|@vmodules" \
 -ldflags "$work/Studio.o $out/libSci.a -lc++ -framework CoreText" -o "$work/MarkDocX" desktop
install -m 755 "$work/MarkDocX" "$bin"
for lib in scintilla lexilla;do
 cp "$out/$lib/License.txt" "$app/Contents/Resources/$lib-License.txt"
done
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier app.markdocx.studio-preview' "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent --sequesterRsrc "$app" "$work/preview.zip"
unzip -tq "$work/preview.zip"
mv "$work/preview.zip" "$out/MarkDocX-Studio-Scintilla-arm64.zip"
echo "$app"

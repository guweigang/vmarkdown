#!/bin/bash
# Use a disposable profile and fixture. Only opt into keyboard events with --pinyin.
set -euo pipefail
cd "$(dirname "$0")/../.."
base=${1:?Pass a matching MarkDocX.app}
fixture=${2:?Pass a Markdown test fixture}
out="$PWD/dist/studio-sci"
src="$PWD/desktop/scintilla"
mkdir -p "$out"
work="$(mktemp -d "$out/test.XXXXXXXX")"
source desktop/ui-module.sh
prepare_ui_module "${UI_DIR:-$HOME/.vmodules/ui}" "$work/modules"
(cd "$work/modules/ui" && patch -p1 < "$src/ui.patch")
MDX_TEST_FLAG=-DMDX_STUDIO_TEST MDX_OBJECT="$work/Studio.o" bash "$src/build.sh" "$out"
clang++ -std=c++20 -mmacosx-version-min=15.0 -fobjc-arc -I"$src" \
 -framework Cocoa -framework QuartzCore -framework CoreText \
 desktop/tests/studio_margin.mm "$work/Studio.o" "$out/libSci.a" -o "$work/studio-margin"
"$work/studio-margin" "$work/margin"
app="$work/DesktopUITest.app"
ditto "$base" "$app"
export MACOSX_DEPLOYMENT_TARGET=15.0
"${VEXE:-v}" -d desktop_ui_test -d studio_sci -cc clang -path "$work/modules|@vlib|@vmodules" \
 -ldflags "$work/Studio.o $out/libSci.a -lc++ -framework CoreText" -o "$work/MarkDocX" desktop
bin="$app/Contents/MacOS/MarkDocX"
install -m 755 "$work/MarkDocX" "$bin"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier app.markdocx.studio-test' "$app/Contents/Info.plist"
codesign --force --sign - "$app"
cp "$fixture" "$work/quote.md"
mkdir -p "$work/home" "$work/plugins" "$work/source"
printf '# 保留的标签页\n' > "$work/source/Keep.md"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" VMD_TEST_PLUGINS="$work/plugins"
unset VMD_TEST_IME VMD_TEST_COMPLETION
run_case(){
 mkdir -p "$work/$1"
 VMD_TEST_CASE="$2" VMD_TEST_STUDIO_SNAPSHOTS="$work/$1" \
 perl -e 'alarm 60;exec {$ARGV[0]} @ARGV' "$bin" -DesktopLanguage zh -DesktopAppearance "$3" "$4" 2>&1 | tee "$work/$1/results.log"
 grep -q '^PASS' "$work/$1/results.log"
}
run_case light studio-scintilla light "$work/quote.md"
VMD_TEST_COMPLETION=1 run_case completion studio-scintilla dark "$work/quote.md"
run_case navigation studio-navigation dark "$work/quote.md"
VMD_TEST_READ_ONLY_SOURCE=1 run_case readonly read-only-save-close light "$work/source/Keep.md"
if [[ "${3:-}" == --pinyin ]];then
 VMD_TEST_IME=1 run_case pinyin studio-scintilla dark "$work/quote.md"
fi
echo "$work"

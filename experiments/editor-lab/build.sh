#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p dist/editor-lab
cd dist/editor-lab
test -d src || ln -s ../../experiments/editor-lab src
mkdir -p deps obj baseline Sources/CodeLab
fetch(){
  test -d "$2" && return 0
  local tmp=$(mktemp -d "$PWD/stage.XXXXXXXX")
  curl -fsSL --retry 3 "$1" | tar -xz -C "$tmp" --strip-components=1
  mv "$tmp" "$2"
}
fetch https://codeload.github.com/CodeEditApp/CodeEditSourceEditor/tar.gz/424453d2232c9912933a3b5a1f3d3df669404ed0 CE
while read -r repo rev; do
 fetch "https://codeload.github.com/$repo/tar.gz/$rev" "deps/${repo##*/}"
done < src/pins
fetch https://www.scintilla.org/scintilla570.tgz scintilla
fetch https://www.scintilla.org/lexilla560.tgz lexilla
for f in scintilla/cocoa/ScintillaView.mm deps/CodeEditTextView/Sources/CodeEditTextView/TextView/TextView+NSTextInput.swift;do
 test -f "baseline/${f##*/}" || cp "$f" baseline/
done
python3 src/local.py
sed 's/static var light/public static var labLight/;s/static var dark/public static var labDark/;/import CodeEditSourceEditor/d' CE/Example/*/*/Extensions/EditorTheme+Default.swift > Sources/CodeEditSourceEditor/LabTheme.swift
python3 src/adapt.py
bash src/sci.sh
set -e

cp src/Fold.swift Sources/CodeEditSourceEditor/
clang++ -std=c++20 -mmacosx-version-min=15.0 -fobjc-arc -Iscintilla/include -Iscintilla/cocoa -Ilexilla/include -Ilexilla/lexlib -c src/Sci.mm -o Sci.o
swiftc -O -target arm64-apple-macosx15.0 -module-cache-path "$PWD/modcache" -D SCI -import-objc-header src/Sci.h src/main.swift src/Engine.swift src/Test.swift Sci.o libSci.a -lc++ -framework Cocoa -framework QuartzCore -framework CoreText -o SciLab
cp src/{main,Engine,Test}.swift Sources/CodeLab/
swift build -c release -j 4 --product CodeLab > local.log 2>&1
bash src/package.sh

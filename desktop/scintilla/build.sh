#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
cd "$1"
fetch(){
 local file=$1 sha=$2
 if [[ ! -f "$file.tgz" ]];then curl -fsSL --retry 2 "https://www.scintilla.org/$file.tgz" -o "$file.tgz"; fi
 echo "$sha  $file.tgz" | shasum -a 256 -c -
}
fetch scintilla570 cc9a20bb7ce9fdd8f4ef32a7ba69fa252fcab47f80a149acaa4f5dd597ea1d01
fetch lexilla560 25a093ead6b57eb0babbc0b6726e2b6919b1449441a86c476184ee1d24ecd730
if ! cmp -s "$src/composition.patch" applied.patch || [[ ! -f libSci.a ]];then
 tar xzf scintilla570.tgz
 tar xzf lexilla560.tgz
 patch -d scintilla -p1 < "$src/composition.patch"
 mkdir -p obj
printf '%s\n' scintilla/src/*.cxx scintilla/cocoa/*.mm lexilla/lexlib/*.cxx lexilla/lexers/LexCPP.cxx |xargs -P 4 -n1 sh -c 'f="$1"; obj="obj/$(basename "$f").o"; clang++ -std=c++20 -O2 -mmacosx-version-min=15.0 -fobjc-arc -Iscintilla/include -Iscintilla/src -Ilexilla/include -Ilexilla/lexlib -c "$f" -o "$obj"' _
ar rcs libSci.a obj/*.o
 cp "$src/composition.patch" applied.patch
fi
clang++ ${MDX_TEST_FLAG:-} -std=c++20 -O2 -mmacosx-version-min=15.0 -fobjc-arc -Iscintilla/include -Iscintilla/cocoa -Ilexilla/include -Ilexilla/lexlib -c "$src/Studio.mm" -o "${MDX_OBJECT:-Studio.o}"

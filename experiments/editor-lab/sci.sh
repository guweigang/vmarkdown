set -e
printf '%s\n' scintilla/src/*.cxx scintilla/cocoa/*.mm lexilla/lexlib/*.cxx lexilla/lexers/LexCPP.cxx |xargs -P 4 -n1 sh -c 'f="$1"; obj="obj/$(basename "$f").o"; [ "$obj" -nt "$f" ] && exit 0; clang++ -std=c++20 -O2 -mmacosx-version-min=15.0 -fobjc-arc -Iscintilla/include -Iscintilla/src -Ilexilla/include -Ilexilla/lexlib -c "$f" -o "$obj"' _
ar rcs libSci.a obj/*.o

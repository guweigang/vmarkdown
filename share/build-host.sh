#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export V_MACOS_V3_NO_FALLBACK=1
out="$PWD/share/generated"
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"${VEXE:-v}" -no-parallel -no-prealloc -gc none -d no_backtrace -d no_segfault_handler \
  -os wasm32_emscripten -arch wasm32 -o "$tmp/host.c" cmd/share-host
grep -q CUSTOM_DEFINE_v3_c_extern_declarations "$tmp/host.c"
emcc "$tmp/host.c" -I src/c -I thirdparty/md4c/src src/c/md4c_bridge.c \
  thirdparty/md4c/src/{md4c,md4c-html,entity}.c -O2 -Wno-pointer-sign -sGLOBAL_BASE=65536 \
  -sMODULARIZE=1 -sEXPORT_ES6=1 -sENVIRONMENT=worker,node -sEXIT_RUNTIME=0 \
  -sALLOW_MEMORY_GROWTH=1 -sSTACK_SIZE=16777216 -sINITIAL_MEMORY=33554432 \
  -sMAXIMUM_MEMORY=268435456 -sSINGLE_FILE=1 -o "$out/host.mjs"

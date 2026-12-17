#!/usr/bin/env bash
set -euo pipefail

compiler="$1"
app="$2"
scratch="$3"
root="$(cd "$(dirname "$0")/.." && pwd)"
llama_revision=1579b02545274244eb159d204218d8dfab37baf0
bridge_revision=28c8d6986388f54f4cb6c2b87e147f265b4dc080
minimum="${MACOSX_DEPLOYMENT_TARGET:-15.0}"

cd "$root"
mkdir -p "$scratch/source" "$scratch/bridge"
llama_archive="${VMD_LLAMA_ARCHIVE:-$scratch/llama.cpp.tar.gz}"
if [[ -z "${VMD_LLAMA_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location --retry 2 \
    "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$llama_revision" --output "$llama_archive"
fi
printf '%s  %s\n' '4dbb399c78926173db017bf6305c2293193d6701def327ecb886790ec8016862' "$llama_archive" | shasum -a 256 --check
tar -xzf "$llama_archive" --strip-components=1 -C "$scratch/source"

for file in llama_embedding_bridge.c llama_embedding_bridge.h; do
  if [[ -n "${VMD_SEMANTIC_BRIDGE_DIR:-}" ]]; then
    cp "$VMD_SEMANTIC_BRIDGE_DIR/$file" "$scratch/bridge/$file"
  else
    curl --fail --silent --show-error --location --retry 2 \
      "https://raw.githubusercontent.com/guweigang/pollydb/$bridge_revision/storage/c/$file" \
      --output "$scratch/bridge/$file"
  fi
done
printf '%s  %s\n' \
  'd7325cac0e8fc35a3dd2568dfac0af4e3325e7dcbcd82d8ddbb6d0b722497afb' "$scratch/bridge/llama_embedding_bridge.c" \
  '26020b3cac385ff2f3ccef6283a0d4c39284901092a34f00aef48e6ff2347c52' "$scratch/bridge/llama_embedding_bridge.h" | shasum -a 256 --check

arch="$(uname -m)"
cmake -S "$scratch/source" -B "$scratch/build" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_OSX_DEPLOYMENT_TARGET="$minimum" \
  -DBUILD_SHARED_LIBS=OFF -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF \
  -DGGML_NATIVE=OFF -DGGML_METAL=OFF -DGGML_OPENMP=OFF -DGGML_BLAS=ON -DGGML_BLAS_VENDOR=Apple
cmake --build "$scratch/build" --target llama --parallel "$(sysctl -n hw.logicalcpu)"

clang -arch "$arch" -mmacosx-version-min="$minimum" -O2 \
  -I"$scratch/source/include" -I"$scratch/source/ggml/include" -I"$scratch/bridge" \
  -c bench/semantic/embedding_bridge.c -o "$scratch/bridge.o"

# A relocatable helper keeps the package independent of Homebrew and of any
# model installed on the build machine.
ggml="$scratch/build/ggml/src"
libs=("$scratch/build/src/libllama.a" "$ggml/libggml.a" "$ggml/libggml-cpu.a"
  "$ggml/ggml-blas/libggml-blas.a" "$ggml/libggml-base.a")
for lib in "${libs[@]}"; do test -f "$lib"; done
helper="$app/Contents/MacOS/vmarkdown-semantic"
MACOSX_DEPLOYMENT_TARGET="$minimum" "$compiler" -prod -cc clang -cflags "-I$scratch/bridge" \
  -ldflags "$scratch/bridge.o ${libs[*]} -lc++ -framework Accelerate -Wl,-dead_strip" \
  -o "$helper" bench/semantic

[[ "$(lipo -archs "$helper")" == "$arch" ]]
[[ "$(xcrun vtool -show-build "$helper" | awk '$1 == "minos" {print $2}')" == "$minimum" ]]
otool -L "$helper" | awk 'NR > 1 && $1 !~ /^\/(usr\/lib|System\/Library)\// { bad = 1; print } END { exit bad }'
mkdir -p "$app/Contents/Resources/semantic"
cp "$scratch/source/LICENSE" "$app/Contents/Resources/semantic/llama.cpp-LICENSE"
codesign --force --sign - "$helper"

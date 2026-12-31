#!/usr/bin/env bash
set -euo pipefail

compiler="$1"
app="$2"
scratch="$3"
root="$(cd "$(dirname "$0")/.." && pwd)"
vjsx="${VMD_VJSX_DIR:-$root/.ci-deps/vjsx}"
if [[ ! -f "$vjsx/v.mod" && -z "${VMD_VJSX_DIR:-}" ]]; then
  vjsx="$root/../vjsx"
fi
if [[ ! -f "$vjsx/v.mod" ]]; then
  printf 'Set VMD_VJSX_DIR to the vjsx checkout used to build the Desktop script helper.\n' >&2
  exit 1
fi
vjsx="$(cd "$vjsx" && pwd)"
mkdir -p "$scratch/modules/vjsx" "$app/Contents/Resources/web-import" "$app/Contents/Resources/plugins"
# The pinned vjsx WebSocket transport imports Homebrew OpenSSL even in a
# bare QuickJS context. Stage it with the unused transport disabled so
# the helper has only macOS system dependencies.
for entry in "$vjsx"/*; do
  name="${entry##*/}"
  [[ "$name" == host_websocket_io.c.v || "$name" == runtime_assets.v ]] && continue
  ln -sfn "$entry" "$scratch/modules/vjsx/$name"
done
cp "$root/desktop/web-import/vjsx-websocket.v.in" "$scratch/modules/vjsx/host_websocket_io.c.v"
cp "$root/desktop/web-import/vmd_websocket_disabled.h" "$scratch/modules/vjsx/"
# Keep QuickJS null pointers at the FFI boundary under the pinned V checker.
cp "$vjsx/runtime_assets.v" "$scratch/modules/vjsx/runtime_assets.v"
if ! grep -q 'fn context_from_c_ctx(c_ctx &C.JSContext) ?&Context' "$vjsx/runtime_assets.v"; then
  (cd "$scratch/modules/vjsx" && git apply "$root/desktop/web-import/vjsx-null-pointers.patch")
fi

quickjs="${VJS_QUICKJS_PATH:-}"
if [[ -z "$quickjs" ]]; then
  quickjs="$(VJS_QUICKJS_WORK_ROOT="$scratch" bash "$vjsx/scripts/ensure-quickjs.sh")"
fi
helper="$app/Contents/MacOS/markdocx-script"
VJS_QUICKJS_PATH="$quickjs" "$compiler" -prod -cc clang -ldflags '-Wl,-dead_strip_dylibs' -d build_quickjs \
  -path "$scratch/modules|@vlib|@vmodules" -o "$helper" "$root/cmd/desktop-script"
# Ensure the distributed executable has no Homebrew or other local dylibs.
if ! otool -L "$helper" | awk 'NR > 1 && $1 !~ /^\/(usr\/lib|System\/Library)\// { bad = 1; print } END { exit bad }'; then
  printf 'The script helper links an unavailable macOS runtime dependency.\n' >&2
  exit 1
fi
codesign --force --sign - "$helper" >&2

defuddle="${VMD_DEFUDDLE_ARCHIVE:-$scratch/defuddle-0.19.13.tgz}"
linkedom="${VMD_LINKEDOM_ARCHIVE:-$scratch/linkedom-0.18.12.tgz}"
if [[ -z "${VMD_DEFUDDLE_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location --retry 5 --retry-all-errors --connect-timeout 15 \
    https://registry.npmjs.org/defuddle/-/defuddle-0.19.13.tgz --output "$defuddle"
fi
if [[ -z "${VMD_LINKEDOM_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location --retry 5 --retry-all-errors --connect-timeout 15 \
    https://registry.npmjs.org/linkedom/-/linkedom-0.18.12.tgz --output "$linkedom"
fi
printf '%s  %s\n' '888a10efc0ce489732036f5cb4fb4f53da39442495632753361c972c3ac2f54e' "$defuddle" \
  'b15cc6324234cd73785619b01a86fd7ada68277f2ec0c571dc0de94d477f750d' "$linkedom" | shasum -a 256 --check
resources="$app/Contents/Resources/web-import"
tar -xOzf "$defuddle" package/dist/index.full.js >"$resources/defuddle.js"
tar -xOzf "$defuddle" package/LICENSE >"$resources/Defuddle-LICENSE"
# The standalone LinkeDOM worker has a single final ESM export line.
# Strip it to load its existing bindings in the restricted classic-script context.
tar -xOzf "$linkedom" package/worker.js | sed '/^export {/d' >"$resources/linkedom.js"
tar -xOzf "$linkedom" package/LICENSE >"$resources/LinkeDOM-LICENSE"
cp "$quickjs/LICENSE" "$resources/QuickJS-LICENSE"
cp "$vjsx/thirdparty/typescript/LICENSE.txt" "$resources/TypeScript-LICENSE"

cp "$root/desktop/web-import/import.js" "$resources/"
cp "$root/examples/plugins/"*.js "$root/examples/plugins/"*.ts "$app/Contents/Resources/plugins/"

# Use declaration files from the exact compiler version embedded in vjsx.
typescript="${VMD_TYPESCRIPT_ARCHIVE:-$vjsx/typescript-5.9.3.tgz}"
if [[ ! -f "$typescript" && -z "${VMD_TYPESCRIPT_ARCHIVE:-}" ]]; then
  typescript="$scratch/typescript-5.9.3.tgz"
  curl --fail --silent --show-error --location --retry 5 --retry-all-errors --connect-timeout 15 \
    https://registry.npmjs.org/typescript/-/typescript-5.9.3.tgz --output "$typescript"
fi
printf '%s  %s\n' '10e108c9cf7d5f2879053dff18515fb405abf2ccef63eaaf017d9c571687a1d3' "$typescript" | shasum -a 256 --check
types="$app/Contents/Resources/plugin-types"
mkdir -p "$types"
tar -tzf "$typescript" | awk '/^package\/lib\/lib\.(es[0-9]|esnext|decorators).*\.d\.ts$/' >"$scratch/plugin-lib-files"
tar -xzf "$typescript" -C "$types" --strip-components=2 -T "$scratch/plugin-lib-files"
cp "$root/desktop/plugin-sdk/markdocx.d.ts" "$types/"
tar -xOzf "$typescript" package/ThirdPartyNoticeText.txt >"$types/ThirdPartyNoticeText.txt"

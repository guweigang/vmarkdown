#!/usr/bin/env bash
# Reuse the staged VJSX module and QuickJS from stage-macos-scripts.sh.
set -euo pipefail
compiler="$1"
app="$2"
scratch="$3"
root="$(cd "$(dirname "$0")/.." && pwd)"
vjsx="${VMD_VJSX_DIR:-$root/.ci-deps/vjsx}"
if [[ ! -f "$vjsx/v.mod" && -z "${VMD_VJSX_DIR:-}" ]]; then vjsx="$root/../vjsx"; fi
quickjs="${VJS_QUICKJS_PATH:-}"
if [[ -z "$quickjs" ]]; then
  quickjs="$(VJS_QUICKJS_WORK_ROOT="$scratch" bash "$vjsx/scripts/ensure-quickjs.sh")"
fi
helper="$app/Contents/MacOS/markdocx-ai"
VJS_QUICKJS_PATH="$quickjs" "$compiler" -prod -cc clang -ldflags '-Wl,-dead_strip_dylibs' -d build_quickjs \
  -path "$scratch/modules|@vlib|@vmodules" -o "$helper" "$root/cmd/document-agent"
otool -L "$helper" | awk 'NR > 1 && $1 !~ /^\/(usr\/lib|System\/Library)\// { bad = 1 } END { exit bad }'
codesign --force --sign - "$helper"
mkdir -p "$scratch/agent"
cp "$root/desktop/agent/"{package.json,package-lock.json,document.mjs,skills.mjs,object-kinds.json,calculate.mjs,changes.mjs,workflow.mjs} "$scratch/agent/"
(cd "$scratch/agent" && npm ci --ignore-scripts --no-fund --no-audit)
"$scratch/agent/node_modules/.bin/esbuild" "$scratch/agent/document.mjs" --bundle --platform=node \
  --format=esm --outfile="$app/Contents/Resources/document-agent.mjs"
cp "$root/desktop/agent/math.mjs" "$scratch/agent/"
"$scratch/agent/node_modules/.bin/esbuild" "$scratch/agent/math.mjs" --bundle --platform=browser \
  --format=iife --minify --outfile="$app/Contents/Resources/math.js"
cp "$scratch/agent/node_modules/mathjax-full/LICENSE" "$app/Contents/Resources/MathJax-LICENSE"

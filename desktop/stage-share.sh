#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/share"
out="$1/Contents/Resources/share"
mkdir -p "$out"
cp native.html "$out/index.html"
node_modules/.bin/tailwindcss -i web/style.css --minify -o "$out/share.css"
node_modules/.bin/esbuild web/native.jsx --loader:.png=dataurl --minify --format=iife --target=es2020 --bundle --outfile="$out/client.js"
cp web/ui/LICENSE.md "$out/ui-license.md"
cp node_modules/echarts/LICENSE "$out/echarts-license.txt"
cp node_modules/echarts/NOTICE "$out/echarts-notice.txt"
cp node_modules/zrender/LICENSE "$out/zrender-license.txt"

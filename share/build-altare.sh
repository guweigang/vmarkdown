#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p generated
node_modules/.bin/esbuild altare.mjs --platform=node --format=esm --target=es2020 --minify --bundle --outfile=generated/altare.mjs

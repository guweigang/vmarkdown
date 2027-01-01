#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p generated
sh build-altare.sh
bash build-host.sh
node web/build.mjs

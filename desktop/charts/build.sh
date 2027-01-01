#!/bin/bash
set -eu
dir="$(cd "$(dirname "$0")" && pwd)"
xcrun swiftc -parse-as-library -module-name MarkDocXCharts -O -target "$(uname -m)-apple-macos${MACOSX_DEPLOYMENT_TARGET:-15.0}" -emit-object "$dir/ChartRenderer.swift" -o "$1"

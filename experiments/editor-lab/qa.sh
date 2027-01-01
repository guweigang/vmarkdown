#!/bin/bash
set -eu
cd "$(dirname "$0")/../../dist/editor-lab"
for r in 1 2 3;do
mkdir -p qa; for e in Scintilla CodeEdit; do LAB_QA="$PWD/qa" /usr/bin/time -l perl -e 'alarm 65;exec {$ARGV[0]} @ARGV' "$PWD/Preview/$e Lab.app/Contents/MacOS/Lab" --lab-qa > qa/$e.log 2>&1; grep -E 'DONE|error:|Exception|Abort|maximum resident|^start' qa/$e.log|head; done
mkdir -p "round$r"; cp qa/*.log "round$r/"
done
python3 src/check.py

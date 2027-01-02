#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/probe.c" <<'C'
#include <stdio.h>
#include <stdlib.h>
void mdx_copy_preview(void *out,const unsigned char *bytes,int n){fwrite(bytes,1,n,stdout);}
int mdx_run_preview(void (*callback)(const char*,void*)){callback(getenv("DOC"),NULL);return 0;}
C
clang -c "$tmp/probe.c" -o "$tmp/probe.o"
v -cc clang -ldflags "$tmp/probe.o" -o "$tmp/check" desktop/finder/preview
cp desktop/tests/sources/template.md "$tmp/example.md"
printf '# Hello\n\n<script>alert(1)</script>\n\n![a](https://invalid.example)\n' >"$tmp/example.mdx"
DOC="$tmp/example.mdx" "$tmp/check" >"$tmp/mdx.html"
grep -Fq '<h1>Hello</h1>' "$tmp/mdx.html"
! grep -Eq '<script| src=' "$tmp/mdx.html" || exit 1
DOC="$tmp/example.md" "$tmp/check" >"$tmp/md.html"
grep -Fq '<table>' "$tmp/md.html"
grep -Fq '<svg ' "$tmp/md.html"
grep -Fq '>1200</text>' "$tmp/md.html"
! grep -Eq '@table quotes|mdx-chart' "$tmp/md.html" || exit 1
for kind in grouped combo percent lines dual; do
  sed "s/dual/$kind/g" "$tmp/example.md" >"$tmp/chart.md"
  DOC="$tmp/chart.md" "$tmp/check" >"$tmp/chart.html"
  grep -Fq '>南桥实业</text>' "$tmp/chart.html"
done
! grep -q 'vmd-template' "$tmp/md.html" || exit 1
if [[ -n ${1:-} ]];then
 DOC="$1" "$tmp/check" >"$tmp/native.html"
 grep -Fq '采购报告' "$tmp/native.html"
 ! grep -Fq 'language-mdx-chart' "$tmp/native.html" || exit 1
fi
echo 'PASS Quick Look rendering'

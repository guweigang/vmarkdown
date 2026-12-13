#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || "$(uname -s)" != Darwin ]]; then
  printf 'Usage on macOS: %s /path/to/v /path/to/ui\n' "$0" >&2
  exit 2
fi

compiler="$1"
ui_dir="$(cd "$2" && pwd)"
root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${ui_dir##*/}" != ui || ! -f "$ui_dir/v.mod" ]]; then
  printf 'Use a vlang/ui checkout named ui.\n' >&2
  exit 2
fi
if [[ "$compiler" == */* ]]; then
  compiler="$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")"
fi

cd "$root"
scratch="$(mktemp -d /tmp/vmd-desktop-ui.XXXXXX)"
trap 'rm -rf "$scratch"' EXIT
source desktop/ui-module.sh
prepare_ui_module "$ui_dir" "$scratch/modules"
module_path="$scratch/modules|@vlib|@vmodules"
"$compiler" -cc clang -path "$module_path" test desktop

mkdir -p "$scratch/DesktopUITest.app/Contents/MacOS" "$scratch/documents"
app="$scratch/DesktopUITest.app"
binary="$app/Contents/MacOS/vmarkdown-desktop"
cp desktop/Info.plist "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.vmarkdown.welcome-open-test' "$app/Contents/Info.plist"
fixture="$scratch/documents/Welcome Open Check.md"
printf '# Welcome Open Check\n\nThe native file picker opened this Markdown document.\n' > "$fixture"
"$compiler" -cc clang -d desktop_ui_test -path "$module_path" -o "$binary" desktop

mixed_fixture="$scratch/documents/Edit Save Check.md"
cat >"$mixed_fixture" <<'MARKDOWN'
# Edit and save

中文写作🙂

- First item
- Second item

| Header | Other |
| --- | --- |
| Table cell | Value |

```text
fenced-code-check
```

See the footnote[^note].

[^note]: Footnote detail.
MARKDOWN
for ((section = 1; section <= 80; section++)); do
  printf '\n## Section %d\n\nAdditional verification paragraph.\n' "$section" >> "$mixed_fixture"
done

VMD_TEST_CASE=edit-save perl -e 'alarm shift; exec @ARGV or die $!' 60 "$binary" "$mixed_fixture"
VMD_TEST_CASE=language perl -e 'alarm shift; exec @ARGV or die $!' 30 "$binary" "$fixture"
VMD_TEST_MARKDOWN="$fixture" perl -e 'alarm shift; exec @ARGV or die $!' 30 "$binary" "$scratch/documents"

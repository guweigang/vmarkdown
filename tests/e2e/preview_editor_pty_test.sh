#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <vmarkdown-binary>" >&2
  exit 2
fi

binary="$1"
if [[ ! -x "$binary" ]]; then
  echo "vmarkdown binary is not executable: $binary" >&2
  exit 2
fi
if ! command -v expect >/dev/null 2>&1; then
  echo "expect is required for the preview PTY regression" >&2
  exit 2
fi

test_tmp="$(mktemp -d "${TMPDIR:-/tmp}/vmarkdown-pty.XXXXXX")"
trap 'rm -rf -- "$test_tmp"' EXIT

fixture="$test_tmp/fixture.md"
original="$test_tmp/original.md"
printf '# PTY fixture\n\nstable buffer `inline-code-check`\n' > "$fixture"
cp "$fixture" "$original"

shift_fixture="$test_tmp/shift.md"
{
  printf '# Shift fixture\n\n[^note] first needle `inline-code-check`\n\nmiddle needle 中文搜索\n\nlast needle 中文搜索\n\n'
  for ((row = 1; row <= 32; row++)); do
    printf 'Filler row %d.\n\n' "$row"
  done
  printf '[^note]: Shift note destination.\n'
} > "$shift_fixture"

# The palette assertions need an ANSI-capable terminal even in headless CI.
unset NO_COLOR
TERM=xterm-256color expect "$(dirname "$0")/preview_editor_pty.exp" "$binary" "$fixture" "$shift_fixture"
cmp "$original" "$fixture"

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

run_native_test() {
  perl -e '
    my ($limit, $report, @command) = @ARGV;
    my $pid = fork();
    die "fork: $!" unless defined $pid;
    unless ($pid) { exec @command or die "exec: $!"; }
    $SIG{ALRM} = sub {
      print STDERR "Native UI regression timed out. Sampling VMD process $pid.\n";
      system("/usr/bin/sample", $pid, 2, 10, "-file", $report);
      kill "KILL", $pid;
      waitpid($pid, 0);
      if (open my $stack, "<", $report) {
        print STDERR scalar(<$stack>) for 1..120;
      }
      exit 124;
    };
    alarm $limit;
    waitpid($pid, 0);
    alarm 0;
    exit(($? & 127) ? 128 + ($? & 127) : $? >> 8);
  ' "$1" "$scratch/native-timeout.txt" "$binary" "$2"
}

VMD_TEST_CASE=edit-save run_native_test 60 "$mixed_fixture"
VMD_TEST_CASE=language run_native_test 30 "$fixture"
VMD_TEST_MARKDOWN="$fixture" run_native_test 30 "$scratch/documents"

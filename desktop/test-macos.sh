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
cp desktop/Info.plist "$app/Contents/Info.plist"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
binary="$app/Contents/MacOS/$executable"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.vmarkdown.welcome-open-test' "$app/Contents/Info.plist"
fixture="$scratch/documents/Welcome Open Check.md"
printf '# Welcome Open Check\n\nThe native file picker opened this Markdown document.\n' > "$fixture"
"$compiler" -cc clang -d desktop_ui_test -path "$module_path" -o "$binary" desktop
bash desktop/stage-macos-rg.sh "$app/Contents/MacOS" "$app/Contents/Resources/ripgrep"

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
  local timeout="$1"
  shift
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
  ' "$timeout" "$scratch/native-timeout.txt" "$binary" "$@"
}

VMD_TEST_CASE=edit-save run_native_test 60 "$mixed_fixture"
VMD_TEST_CASE=language run_native_test 30 "$fixture"
VMD_TEST_MARKDOWN="$fixture" run_native_test 30
nested_fixture="$scratch/documents/Nested List Check.md"
printf '%s' '- Parent' > "$nested_fixture"
VMD_TEST_CASE=nested-list run_native_test 45 "$nested_fixture"
move_fixture="$scratch/documents/Move List Check.md"
printf '%s\n' '- Parent' '- Move' '  - Child' > "$move_fixture"
VMD_TEST_CASE=move-list run_native_test 45 "$move_fixture"

workspace="$scratch/workspace"
nested="$workspace/Z Projects/2026/Notes/Design.md"
inside="$workspace/Readme.md"
outside="$scratch/documents/Outside.md"
mkdir -p "$(dirname "$nested")"
for ((folder = 1; folder <= 80; folder++)); do
  mkdir "$workspace/Folder $folder"
done
printf '# Design\n' > "$nested"
printf '# Readme\n' > "$inside"
printf '# Outside\n' > "$outside"
VMD_TEST_CASE=file-tree run_native_test 45 "$workspace" "$nested" "$inside" "$outside"

search_root="$scratch/search"
mkdir "$search_root"
printf '# Draft\n\n磁盘匹配\n' > "$search_root/Draft.md"
printf '# Saved\n\n' > "$search_root/Saved 中文.md"
for ((line = 1; line <= 75; line++)); do
  printf 'Paragraph %s for the scroll regression.\n\n' "$line" >> "$search_root/Saved 中文.md"
done
printf '磁盘匹配\n' >> "$search_root/Saved 中文.md"
for ((line = 1; line <= 90; line++)); do
  printf '队列条目 %s\n\n' "$line" >> "$search_root/Queue.md"
done
VMD_TEST_CASE=workspace-search run_native_test 45 "$search_root" "$search_root/Draft.md"

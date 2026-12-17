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

semantic_helper="${VMARKDOWN_SEMANTIC_HELPER:-}"
semantic_model="${VMARKDOWN_SEMANTIC_MODEL:-}"
unset VMARKDOWN_SEMANTIC_HELPER VMARKDOWN_SEMANTIC_MODEL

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
mkdir -p "$app/Contents/Resources"
cp assets/vmarkdown_logo.png "$app/Contents/Resources/"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
binary="$app/Contents/MacOS/$executable"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.vmarkdown.welcome-open-test' "$app/Contents/Info.plist"
fixture="$scratch/documents/Welcome Open Check.md"
printf '# Welcome Open Check\n\nThe native file picker opened this Markdown document.\n' > "$fixture"
"$compiler" -cc clang -d desktop_ui_test -path "$module_path" -o "$binary" desktop
bash desktop/stage-macos-rg.sh "$app/Contents/MacOS" "$app/Contents/Resources/ripgrep"

bash desktop/stage-macos-scripts.sh "$compiler" "$app" "$scratch/scripts"
python3 desktop/tests/run-desktop-scripts.py "$binary" "$scratch"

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
about_fixture="$scratch/documents/About Check.md"
printf 'Original\n' > "$about_fixture"
VMD_TEST_CASE=about run_native_test 45 "$about_fixture"
chrome_fixture="$scratch/documents/Deferred Edit Chrome.md"
printf '# Heading\n\nBody.\n' > "$chrome_fixture"
VMD_TEST_CASE=edit-chrome run_native_test 45 "$chrome_fixture"
review_fixture="$scratch/documents/Tracked Deletion.md"
printf 'Keep x.\n' > "$review_fixture"
VMD_TEST_CASE=tracked-deletion run_native_test 45 "$review_fixture"
history_fixture="$scratch/documents/Edit History.md"
printf '%s' '- First' > "$history_fixture"
VMD_TEST_CASE=edit-history run_native_test 45 "$history_fixture"
row_fixture="$scratch/documents/Edit Row Hit.md"
printf 'First\n\nSecond\n\nThird\n' > "$row_fixture"
VMD_TEST_CASE=edit-row-hit run_native_test 45 "$row_fixture"
activation_fixture="$scratch/documents/Edit Activation Alignment.md"
cat > "$activation_fixture" <<'MARKDOWN'
First

Plain row

Plain baseline workflow with a couple of words.

Mixed `app.php` after.

混合中文 workflow 保持文字对齐。

## Heading freeze

Ordinary prose with several words, a stable insertion point, and enough material to wrap onto another visual line. The paragraph keeps going so it wraps even in a wider window. More text for the wrapped part of the layout, ending with **Wrap target**.

```v
return code_idle_probe
```

- List refresh

> Quote refresh

| Header | Other |
| --- | --- |
| Body cell | Sibling |
MARKDOWN
for appearance in light dark; do
  VMD_TEST_CASE=edit-activation-paint run_native_test 45 -DesktopAppearance "$appearance" "$activation_fixture"
done
code_fixture="$scratch/documents/Code Header and Baseline.md"
printf '## Writing your own `app.php`\n\n```v\nfirst()\n```\n\n' > "$code_fixture"
for ((section = 1; section <= 30; section++)); do
  printf 'Section %d has more text.\n\n' "$section" >> "$code_fixture"
done
printf '## Second snippet\n\n```v\nif ready {\n\tsecond()\n}\n```\n' >> "$code_fixture"
VMD_TEST_CASE=inline-code-baseline run_native_test 45 "$code_fixture"
VMD_TEST_CASE=copy-code run_native_test 45 "$code_fixture"

reader_fixture="$scratch/documents/Progressive Reader Check.md"
printf 'See the footnote[^reader].\n\n' > "$reader_fixture"
for ((section = 1; section <= 400; section++)); do
  printf '## Section %d\n\nLong document windowing and scrolling check.\n\n' "$section" >> "$reader_fixture"
done
printf '[^reader]: Reader footnote.\n' >> "$reader_fixture"
VMD_TEST_CASE=reader-scroll run_native_test 45 "$reader_fixture"
block_fixture="$scratch/documents/Block Edit Check.md"
: > "$block_fixture"
VMD_TEST_CASE=block-edit run_native_test 45 "$block_fixture"
heading_fixture="$scratch/documents/Heading Tab Check.md"
printf '# Heading' > "$heading_fixture"
VMD_TEST_CASE=heading-tab run_native_test 45 "$heading_fixture"
code_fixture="$scratch/documents/Indented Code Check.md"
printf '# Heading\n\n\tfirst' > "$code_fixture"
VMD_TEST_CASE=indented-code run_native_test 45 "$code_fixture"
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

tree_click_root="$scratch/tree-click"
mkdir -p "$tree_click_root/Notes"
printf '# Root document\n' > "$tree_click_root/Root.md"
for ((section = 1; section <= 80; section++)); do
  printf '## Nested section %d\n\nNested content.\n\n' "$section" >> "$tree_click_root/Notes/Nested.md"
done
VMD_TEST_CASE=tree-double-click run_native_test 30 "$tree_click_root/Root.md"

search_root="$scratch/search"
mkdir "$search_root"
printf '# Draft\n\n磁盘匹配\n' > "$search_root/Draft.md"
printf '# Saved\n\n' > "$search_root/Saved 中文.md"
for ((line = 1; line <= 75; line++)); do
  printf 'Paragraph %s for the scroll regression.\n\n' "$line" >> "$search_root/Saved 中文.md"
done
printf '磁盘匹配\n' >> "$search_root/Saved 中文.md"
# Exercise a Markdown result long enough to produce an obstructive native tooltip.
printf '队列 %02048d\n\n' 0 > "$search_root/Queue.md"
for ((line = 1; line <= 90; line++)); do
  printf '队列条目 %s\n\n' "$line" >> "$search_root/Queue.md"
done
VMD_TEST_CASE=workspace-search run_native_test 45 "$search_root" "$search_root/Draft.md"

if [[ -n "$semantic_helper" && -n "$semantic_model" ]]; then
  semantic_root="$scratch/semantic"
  mkdir -p "$semantic_root/资料"
  printf '海底光缆承载全球互联网流量。\n' > "$semantic_root/资料/光缆.md"
  printf 'A recipe for banana bread with walnuts.\n' > "$semantic_root/Recipes.md"
  for ((passage = 1; passage <= 60; passage++)); do
    printf '\nRecipe %s includes a different combination of flour, fruit, butter and spices.\n' "$passage" >> "$semantic_root/Recipes.md"
  done
  mkdir -p "$scratch/model"
  model="$scratch/model/EmbeddingGemma.gguf"
  moved_model="$scratch/model/Relocated EmbeddingGemma.gguf"
  ln "$semantic_model" "$model" 2>/dev/null || cp "$semantic_model" "$model"
  ln "$model" "$moved_model"
  VMARKDOWN_SEMANTIC_HELPER="$semantic_helper" VMARKDOWN_SEMANTIC_DIR="$scratch/semantic-index" \
    VMD_TEST_MODEL_PICKER="$model" VMD_TEST_MOVED_MODEL="$moved_model" VMD_TEST_CASE=workspace-semantic \
    run_native_test 100 "$semantic_root" "$semantic_root/资料/光缆.md"
  database=("$scratch"/semantic-index/*.sqlite)
  [[ "${#database[@]}" == 1 ]]
  [[ "$(sqlite3 "${database[0]}" 'SELECT count(*) FROM documents')" == 1 ]]
  [[ "$(sqlite3 "${database[0]}" 'SELECT path FROM documents')" == */Recipes.md ]]
fi

memory_workspace="$scratch/memory-budget"
mkdir "$memory_workspace"
printf '# Start\n' > "$memory_workspace/Start.md"
for ((folder = 0; folder < 18; folder++)); do
  mkdir "$memory_workspace/folder-$folder"
  for ((section = 0; section < 120; section++)); do
    printf '## Section %d\n\nMeasured paragraph in document %d.\n\n- List item\n' "$section" "$folder"
  done > "$memory_workspace/folder-$folder/Long.md"
done
VMD_TEST_CASE=memory-budget VMD_MEMORY_ROUNDS=1 VMD_MEMORY_FIXTURES="$memory_workspace" \
  run_native_test 60 "$memory_workspace" "$memory_workspace/Start.md"

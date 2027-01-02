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

semantic_helper="${MARKDOCX_SEMANTIC_HELPER:-}"
semantic_model="${MARKDOCX_SEMANTIC_MODEL:-}"
unset MARKDOCX_SEMANTIC_HELPER MARKDOCX_SEMANTIC_MODEL

cd "$root"
scratch="$(mktemp -d /tmp/vmd-desktop-ui.XXXXXX)"
trap 'rm -rf "$scratch"' EXIT
source desktop/ui-module.sh
prepare_ui_module "$ui_dir" "$scratch/modules"
module_path="$scratch/modules|@vlib|@vmodules"
MDX_NATIVE_FIXTURE="$scratch/format" "$compiler" -cc clang -path "$module_path" test desktop
clang -fobjc-arc -framework Foundation desktop/tests/upgrade.m -o "$scratch/upgrade"
"$scratch/upgrade"
clang -fblocks -framework Cocoa -framework QuartzCore -framework Security -framework UniformTypeIdentifiers -framework WebKit -framework ImageIO desktop/tests/account_profile.m -o "$scratch/account-profile"
"$scratch/account-profile" assets/markdocx.png
clang -fobjc-arc -framework Cocoa desktop/tests/source_layout.m -o "$scratch/source-layout"
"$scratch/source-layout"
clang -fblocks -framework Cocoa desktop/tests/workbench_panel.m -o "$scratch/workbench-panel"
"$scratch/workbench-panel"

mkdir -p "$scratch/DesktopUITest.app/Contents/MacOS" "$scratch/documents"
app="$scratch/DesktopUITest.app"
cp desktop/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp assets/MarkDocX.icns assets/markdocx.png "$app/Contents/Resources/"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
binary="$app/Contents/MacOS/$executable"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier app.markdocx.welcome-open-test' "$app/Contents/Info.plist"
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
  local result=0
  run_native_once "$@" || result=$?
  if [[ $result == 75 && "${VMD_TEST_DRAG_DEACTIVATE:-}" != 1 ]] &&
     grep -q '^Drag scroll interrupted: .* focused=false$' "$scratch/native-render.log"; then
    case "${VMD_TEST_CASE:-}" in
      table-fill|long-drag-selection)
        echo "Lost focus during $VMD_TEST_CASE. Retrying once with a fresh plugin directory." >&2
        local retry_plugins
        retry_plugins=$(mktemp -d "$scratch/retry-plugins.XXXXXX") || return 1
        VMD_TEST_PLUGINS="$retry_plugins" run_native_once "$@"
        return $?
        ;;
    esac
  fi
  return "$result"
}

run_native_once() {
  local timeout="$1"
  local result=0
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
  ' "$timeout" "$scratch/native-timeout.txt" "$binary" "$@" 2>&1 | tee "$scratch/native-render.log" || result=$?
  if grep -Eq '^ui: duplicate (element id|sibling key)' "$scratch/native-render.log"; then
    echo "Rejected native view update in ${VMD_TEST_CASE:-default}" >&2
    return 1
  fi
  return "$result"
}

for paged in 0 1; do
  data_dir="$scratch/data-$paged"
  mkdir -p "$data_dir/plugins"
  cp desktop/tests/purchase-data.md "$data_dir/包装耗材采购报告.md"
  theme=light
  if [[ "$paged" == 1 ]]; then theme=dark; fi
  python3 -c 'print("# 采购报告\n\n上一行\n采购 `report` "+"核对金额"*22+"\n下一行\n\n- `php-worker` for external PHP application execution\n- `vjsx` for embedded TypeScript JavaScript logic")' >"$data_dir/多击选择.md"
  printf '# 采购报告\n\n供应商 alpha beta 核对报价。\n\n交付日期 **下周**。\n' >"$data_dir/编辑行为.md"
  VMD_TEST_CASE=native-behavior VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 40 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/编辑行为.md"
  VMD_TEST_CASE=multi-click VMD_TEST_CLICK_CALLBACK=1 VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 35 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/多击选择.md"
  VMD_TEST_CASE=multi-click VMD_TEST_CLICK_CALLBACK=0 VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 35 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/多击选择.md"
  if [[ "$paged" == 1 ]]; then
    awk '/归档记录/{print "<!-- pagebreak -->\n"} {print}' desktop/tests/text-drop.md >"$data_dir/拖放验收.md"
  else
    cp desktop/tests/text-drop.md "$data_dir/拖放验收.md"
  fi
  for kind in span spancopy spancancel code; do
    VMD_TEST_CASE=text-drop VMD_DROP_KIND="$kind" VMD_TEST_FORMAT_PAGED="$paged" \
      VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 35 -DesktopLanguage chinese \
      -DesktopAppearance "$theme" "$data_dir/拖放验收.md"
  done
  printf '# 归档记录\n\n采购部意见：等待复核。\n\n复核后交付财务。\n' >"$data_dir/归档记录.md"
  for kind in move copy cancel locked readonly quick; do
    VMD_TEST_CASE=tab-drop VMD_DROP_KIND="$kind" VMD_TEST_PLUGINS="$data_dir/plugins" \
      run_native_test 35 -DesktopLanguage chinese -DesktopAppearance "$theme" "$data_dir/拖放验收.md"
  done
  cp desktop/tests/selection-switch.md "$data_dir/采购验收.md"
  VMD_TEST_CASE=selection-switch VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 180 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/采购验收.md"
  VMD_TEST_CASE=document-data VMD_DATA_NATIVE="$paged" VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 60 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/包装耗材采购报告.md"
  mkdir -p "$data_dir/template"
  cp desktop/tests/purchase-template.md "$data_dir/template/采购模板.md"
  VMD_TEST_CASE=parameter-template VMD_DATA_NATIVE="$paged" VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/plugins" run_native_test 60 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/template/采购模板.md"
  mkdir -p "$data_dir/designer/plugins"
  cp desktop/tests/purchase-template.md "$data_dir/designer/采购报告.md"
  printf '\n需经财务复核。\n' >> "$data_dir/designer/采购报告.md"
  VMD_TEST_CASE=template-designer VMD_DATA_NATIVE="$paged" VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$data_dir/designer/plugins" run_native_test 65 -DesktopLanguage chinese \
    -DesktopAppearance "$theme" "$data_dir/designer/采购报告.md"
done

mkdir -p "$scratch/fill"
python3 desktop/tests/sources/workbook.py "$scratch/fill"
cp desktop/tests/sources/purchase.{csv,json} "$scratch/fill/"
for ext in csv json xlsx; do
  fill="$scratch/fill/$ext"
  mkdir -p "$fill/plugins"
  cp desktop/tests/sources/template.md "$fill/采购模板.md"
  printf 'existing' >"$fill/occupied.mdocx"
  paged=0
  if [[ "$ext" == xlsx ]]; then paged=1; fi
  VMD_SOURCE_DATA="$scratch/fill/purchase.$ext" VMD_TEST_CASE=source-fill VMD_DATA_NATIVE="$paged" VMD_TEST_FORMAT_PAGED="$paged" \
    VMD_TEST_PLUGINS="$fill/plugins" run_native_test 75 -DesktopLanguage chinese "$fill/采购模板.md"
done

# The refresh regression deliberately mutates its copy, never the shared fixture.
mkdir -p "$scratch/fill/automation/plugins"
automation_dir="$(cd "$scratch/fill/automation" && pwd -P)"
cp desktop/tests/sources/{purchase,april}.csv "$automation_dir/"
cp desktop/tests/sources/template.md "$automation_dir/采购模板.md"
printf 'existing' >"$automation_dir/occupied.mdocx"
VMD_TEST_AUTOMATION=1 VMD_TEST_REFRESH=1 VMD_DATA_SHOTS="$automation_dir" \
  VMD_SOURCE_DATA="$automation_dir/purchase.csv" VMD_TEST_CASE=source-fill \
  VMD_TEST_FORMAT_PAGED=1 VMD_TEST_PLUGINS="$automation_dir/plugins" \
  run_native_test 75 -DesktopLanguage chinese -DesktopAppearance dark "$automation_dir/采购模板.md"

VMD_TEST_CASE=format-conversion run_native_test 60 "$scratch/format/采购报告.md"
cat > "$scratch/format/采购评估.md" <<'REPORT'
# 采购评估报告

建议按本季度的实际用量集中采购，分两批送达一号仓库。

## 报价明细

| 采购项目 | 数量 | 单价（元） | 小计（元） |
| --- | ---: | ---: | ---: |
| 茶叶礼盒 | 10 | 85.00 | 850.00 |
| 咖啡豆 | 6 | 70.00 | 420.00 |
REPORT
for pair in chinese:light:0 english:dark:1; do
  IFS=: read -r lang theme paged <<<"$pair"
  VMD_TEST_FORMAT_PAGED="$paged" VMD_TEST_CASE=editor-polish run_native_test 45 -DesktopLanguage "$lang" -DesktopAppearance "$theme" "$scratch/format/样例.mdocx" "$scratch/format/采购评估.md"
done
bash desktop/stage-share.sh "$app"
node share/host-snapshot-test.mjs "$scratch/format/异地 交付/host.json"
clang -fobjc-arc -fblocks -framework Cocoa -framework WebKit desktop/tests/share_snapshot.m -o "$scratch/share-preview"
"$scratch/share-preview" "$app/Contents/Resources/share" "$scratch/format/异地 交付/mixed.json"
VMD_TEST_CASE=edit-save run_native_test 60 "$mixed_fixture"
tail_fixture="$scratch/documents/Source Tail.md"
awk 'BEGIN { for(i=1;i<370;i++) print "中文 Markdown 段落和图片。"; printf "![示例](https://example.org/"; for(i=0;i<180;i++) printf "long-image-component%%20"; print ")" }' > "$tail_fixture"
for width in 1100 550; do
  VMD_TAIL_WIDTH="$width" VMD_TEST_CASE=source-tail run_native_test 45 "$tail_fixture"
done
about_fixture="$scratch/documents/About Check.md"
printf 'Original\n' > "$about_fixture"
VMD_TEST_CASE=about run_native_test 45 "$about_fixture"
chrome_fixture="$scratch/documents/Deferred Edit Chrome.md"
printf '# Heading\n\nBody.\n' > "$chrome_fixture"
VMD_TEST_CASE=edit-chrome run_native_test 45 "$chrome_fixture"
review_fixture="$scratch/documents/Tracked Deletion.md"
printf 'Keep x.\n' > "$review_fixture"
paged_fixture="$scratch/documents/Paged Edit.md"
printf "Keep x.\n" > "$paged_fixture"
long_fixture="$scratch/documents/LongEdit.md"
for ((section = 0; section < 1200; section++)); do
  printf '第 %d 段。项目组已核对本月预算、发票和合同，待财务复核后归档。\n\n' "$section"
done > "$long_fixture"
printf '终稿核对\n\n保留结尾。\n' >> "$long_fixture"
VMD_TEST_CASE=long-edit run_native_test 100 "$long_fixture"
stability_fixture="$scratch/documents/Stability.md"
printf '稳定性回归。\n\n第二段正文。\n' > "$stability_fixture"
VMD_TEST_CASE=stability run_native_test 75 "$stability_fixture"
delivery_fixture="$scratch/documents/Bookshop.md"
cp desktop/tests/bookshop.md "$delivery_fixture"
VMD_TEST_CASE=delivery run_native_test 75 "$delivery_fixture"
image_fixture="$scratch/documents/采购报告.md"
cp desktop/tests/purchase-report-images.md "$image_fixture"
VMD_TEST_CASE=image-layout run_native_test 90 "$image_fixture"
wrap_fixture="$scratch/documents/采购报告-环绕.md"
cp desktop/tests/purchase-report-wrap.md "$wrap_fixture"
VMD_TEST_CASE=image-wrap run_native_test 90 "$wrap_fixture"
inline_fixture="$scratch/documents/Inline Format.md"
printf '采购报价\n\n甲(乙)丙。\n' > "$inline_fixture"
for paged in 0 1; do
  VMD_TEST_FORMAT_PAGED="$paged" VMD_TEST_CASE=inline-format run_native_test 55 "$inline_fixture"
done
quote_fixture="$scratch/documents/采购报价单.md"
cp desktop/tests/quote-selection.md "$quote_fixture"
VMD_TEST_CASE=quote-selection run_native_test 100 "$quote_fixture"
VMD_TEST_CASE=table-insert-press run_native_test 75 "$quote_fixture"
VMD_TEST_INSERT_ZOOM=50 VMD_TEST_CASE=table-insert-press run_native_test 75 "$quote_fixture"
VMD_TEST_INSERT_MOMENTUM=1 VMD_TEST_CASE=table-insert-press run_native_test 75 "$quote_fixture"
for zoom in 0 50; do
  VMD_TEST_CASE=table-plus-edges VMD_TEST_PLUS_ZOOM="$zoom" run_native_test 55 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_PLUGINS="$scratch/table-edge-plugins-$paged" VMD_TEST_TABLE_EDGES_PAGED="$paged" VMD_TEST_CASE=table-edges run_native_test 55 "$quote_fixture"
  for width in 1100 620; do
    VMD_TEST_TABLE_AXIS_PAGED="$paged" VMD_TEST_TABLE_AXIS_WIDTH="$width" VMD_TEST_CASE=table-axis run_native_test 55 "$quote_fixture"
  done
done
for viewport in 620:0 620:50 620:125 620:200 1100:100 1100:150; do
  VMD_TEST_RAIL_WIDTH="${viewport%:*}" VMD_TEST_RAIL_ZOOM="${viewport#*:}" VMD_TEST_CASE=table-rails run_native_test 65 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_PLUGINS="$scratch/table-range-plugins-$paged" VMD_TEST_TABLE_RANGE_PAGED="$paged" VMD_TEST_CASE=table-range run_native_test 125 "$quote_fixture"
done
# Small headers must leave the amount in the first data row draggable.
# At high zoom the same drag also exercises horizontal scrolling.
for viewport in 550:50 620:200; do
  VMD_TEST_PLUGINS="$scratch/table-range-plugins-$viewport" VMD_TEST_TABLE_RANGE_PAGED=1 \
    VMD_TEST_RANGE_WIDTH="${viewport%:*}" VMD_TEST_RANGE_ZOOM="${viewport#*:}" VMD_TEST_RANGE_AMOUNT=1 \
    VMD_TEST_CASE=table-range run_native_test 125 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_TABLE_CONTEXT_PAGED="$paged" VMD_TEST_CASE=table-context run_native_test 65 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_TABLE_AXIS_DRAG_PAGED="$paged" VMD_TEST_CASE=table-axis-drag run_native_test 75 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_TABLE_BLOCK_PAGED="$paged" VMD_TEST_PLUGINS="$scratch/table-block-plugins-$paged" VMD_TEST_CASE=table-block-drag run_native_test 75 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_TABLE_FILL_PAGED="$paged" VMD_TEST_PLUGINS="$scratch/table-fill-plugins-$paged" VMD_TEST_CASE=table-fill run_native_test 75 "$quote_fixture"
done
for paged in 0 1; do
  VMD_TEST_TABLE_FILL_PAGED="$paged" VMD_TEST_PLUGINS="$scratch/table-auto-fill-plugins-$paged" VMD_TEST_CASE=table-auto-fill run_native_test 75 "$quote_fixture"
done
drag_fixture="$scratch/documents/Edit Drag Selection.md"
cp desktop/tests/edit-drag-selection.md "$drag_fixture"
# All 132 gestures share one process. Hosted Macs can take over 75 s
# even while the last paged gestures are still advancing normally.
VMD_TEST_CASE=edit-drag-selection run_native_test 180 "$drag_fixture"
long_drag_fixture="$scratch/documents/Long Drag Selection.md"
for ((section = 0; section < 240; section++)); do
  if ((section > 0 && section % 12 == 0)); then
    printf '%s\n\n' '<!-- pagebreak -->'
  fi
  printf '核验记录 %03d。采购组已核对合同、发票和付款凭证，引用 `SUM(B2:B3)`，并确认本段所有中文和数字都保留。\n\n' "$section"
done > "$long_drag_fixture"
# Opt in locally because this moves focus to Finder.
if [[ "${VMD_TEST_FOCUS_LOSS:-}" == 1 ]]; then
  VMD_TEST_DRAG_DEACTIVATE=1 VMD_TEST_CASE=long-drag-selection run_native_test 45 "$long_drag_fixture"
  VMD_TEST_DRAG_DEACTIVATE=1 VMD_TEST_TABLE_FILL_PAGED=1 VMD_TEST_PLUGINS="$scratch/focus-fill" \
    VMD_TEST_CASE=table-fill run_native_test 45 "$quote_fixture"
fi
for appearance in light dark; do
  VMD_TEST_CASE=long-drag-selection run_native_test 180 -DesktopAppearance "$appearance" "$long_drag_fixture"
  VMD_TEST_CASE=long-drag-edit run_native_test 180 -DesktopAppearance "$appearance" "$long_drag_fixture"
done
command_fixture="$scratch/documents/Commands.md"
printf '# 体验指南\n\n选择一段正文。\n' > "$command_fixture"
VMD_TEST_CASE=commands run_native_test 60 "$command_fixture"
VMD_TEST_CASE=header-toolbar run_native_test 30 "$command_fixture"
VMD_TEST_CASE=document-tabs run_native_test 30 "$command_fixture"
dirty_tab_dir="$scratch/documents/Dirty Tab"
mkdir -p "$dirty_tab_dir"
printf '# 保留的标签页\n' > "$dirty_tab_dir/Keep.md"
for appearance in light dark; do
  VMD_TEST_CASE=dirty-document-tab run_native_test 30 -DesktopAppearance "$appearance" "$dirty_tab_dir/Keep.md"
  VMD_TEST_CASE=crowded-dirty-tabs run_native_test 40 -DesktopAppearance "$appearance" "$dirty_tab_dir/Keep.md"
  printf '原始采购说明。\n' > "$dirty_tab_dir/采购说明.md"
  VMD_TEST_CASE=dirty-tab-lifecycle run_native_test 35 -DesktopAppearance "$appearance" "$dirty_tab_dir/采购说明.md"
  VMD_TEST_CASE=rapid-dirty-tab-history run_native_test 40 -DesktopAppearance "$appearance" "$dirty_tab_dir/采购说明.md"
done
read_only_fixture="$scratch/documents/Read Only.md"
for ((section = 1; section <= 45; section++)); do
  printf '采购记录 %02d。验收中文、链接和原有草稿。\n\n' "$section"
done > "$read_only_fixture"
printf '[跳转](#acceptance)\n\n## Acceptance\n\n保留正文。\n' >> "$read_only_fixture"
for appearance in light dark; do
  VMD_TEST_CASE=footer-modes run_native_test 45 -DesktopAppearance "$appearance" "$read_only_fixture"
done
VMD_TEST_CASE=read-only-editor run_native_test 45 -DesktopAppearance light "$read_only_fixture"
paged_read_only_fixture="$scratch/documents/Paged Read Only.md"
cp "$read_only_fixture" "$paged_read_only_fixture"
VMD_TEST_READ_ONLY_PAGED=1 VMD_TEST_CASE=read-only-editor run_native_test 45 -DesktopAppearance dark "$paged_read_only_fixture"
# Run separately on Macs configured to switch away from Pinyin on reactivation.
if [[ "${VMD_TEST_PINYIN_RESET:-}" == 1 ]]; then
  printf '拼音候选测试。\n' > "$dirty_tab_dir/拼音测试.md"
  printf '核对🙂旧版报价与交付日期，保留其他正文。\n' > "$dirty_tab_dir/拼音替换.md"
  printf '拼音段落测试。\n' > "$dirty_tab_dir/拼音选区.md"
  VMD_TEST_CASE=system-pinyin-app-switch run_native_test 45 "$dirty_tab_dir/拼音测试.md"
  VMD_TEST_CASE=system-pinyin-replace run_native_test 50 "$dirty_tab_dir/拼音替换.md"
  VMD_TEST_CASE=system-pinyin-passage run_native_test 55 "$dirty_tab_dir/拼音选区.md"
  unset VMD_TEST_PINYIN_RESET
fi
if [[ "${VMD_TEST_SYSTEM_PINYIN:-}" == 1 ]]; then
  printf '拼音候选测试。\n' > "$dirty_tab_dir/拼音测试.md"
  VMD_TEST_CASE=system-pinyin run_native_test 40 "$dirty_tab_dir/拼音测试.md"
  VMD_TEST_CASE=system-pinyin-escape run_native_test 75 "$dirty_tab_dir/拼音测试.md"
  VMD_TEST_CASE=system-pinyin-app-switch run_native_test 45 "$dirty_tab_dir/拼音测试.md"
  VMD_TEST_CASE=system-pinyin-commands run_native_test 40 "$dirty_tab_dir/拼音测试.md"
  printf '跨应用拼音测试。\n' > "$dirty_tab_dir/拼音续输.md"
  VMD_TEST_CASE=system-pinyin-resume run_native_test 45 "$dirty_tab_dir/拼音续输.md"
  printf '核对🙂旧版报价与交付日期，保留其他正文。\n' > "$dirty_tab_dir/拼音替换.md"
  VMD_TEST_CASE=system-pinyin-replace run_native_test 50 "$dirty_tab_dir/拼音替换.md"
  printf '拼音段落测试。\n' > "$dirty_tab_dir/拼音选区.md"
  VMD_TEST_CASE=system-pinyin-passage run_native_test 55 "$dirty_tab_dir/拼音选区.md"
fi
tab_close_dir="$scratch/documents/Tab Close"
mkdir -p "$tab_close_dir"
printf '# 多标签关闭回归\n' > "$tab_close_dir/Start.md"
VMD_TEST_CASE=tab-close run_native_test 40 "$tab_close_dir/Start.md"
tab_save_close_dir="$scratch/documents/Save and Close"
mkdir -p "$tab_save_close_dir"
printf '# 保留的标签页\n' > "$tab_save_close_dir/Keep.md"
VMD_TEST_CASE=tab-save-close run_native_test 65 "$tab_save_close_dir/Keep.md"
read_only_close_dir="$scratch/documents/Read Only Close"
mkdir -p "$read_only_close_dir"
printf '# 保留的标签页\n' > "$read_only_close_dir/Keep.md"
VMD_TEST_READ_ONLY_BATCH_CLOSE=1 VMD_TEST_CASE=tab-save-close run_native_test 65 "$read_only_close_dir/Keep.md"
for source in 0 1; do
  VMD_TEST_READ_ONLY_SOURCE="$source" VMD_TEST_CASE=read-only-save-close run_native_test 45 "$read_only_close_dir/Keep.md"
done
for scenario in prose source background; do
  retry_dir="$scratch/documents/Save Retry $scenario"
  mkdir -p "$retry_dir"
  printf '# 保留的标签页\n' > "$retry_dir/Keep.md"
  source=0
  background=0
  if [[ "$scenario" != prose ]]; then source=1; fi
  if [[ "$scenario" == background ]]; then background=1; fi
  VMD_TEST_READ_ONLY_SOURCE="$source" VMD_TEST_RETRY_BACKGROUND="$background" VMD_TEST_CASE=tab-save-retry run_native_test 45 "$retry_dir/Keep.md"
done
for closing in window quit; do
  for scenario in prose source background; do
    retry_dir="$scratch/documents/Save Retry $closing $scenario"
    mkdir -p "$retry_dir"
    printf '# 保留的标签页\n' > "$retry_dir/Keep.md"
    source=0
    background=0
    if [[ "$scenario" != prose ]]; then source=1; fi
    if [[ "$scenario" == background ]]; then background=1; fi
    VMD_TEST_WORKSPACE_CLOSE="$closing" VMD_TEST_READ_ONLY_SOURCE="$source" VMD_TEST_RETRY_BACKGROUND="$background" VMD_TEST_CASE=tab-save-retry run_native_test 45 "$retry_dir/Keep.md"
    [[ -f "$retry_dir/exit-verified" ]]
  done
done
for scenario in idle batch paged publish rename conflict; do
  recovery_dir="$scratch/documents/Draft Recovery $scenario"
  mkdir -p "$recovery_dir"
  printf '# 保留的标签页\n' > "$recovery_dir/Keep.md"
  moment="$scenario"
  source_mode=0
  expected_signal=137
  conflict=0
  paged=0
  if [[ "$scenario" == paged ]]; then moment=batch; paged=1; fi
  if [[ "$scenario" == conflict ]]; then moment=rename; conflict=1; fi
  if [[ "$moment" == publish || "$moment" == rename ]]; then expected_signal=134; source_mode=1; fi
  result=0
  VMD_TEST_DRAFT_RECOVERY_DIR="$recovery_dir/session" VMD_TEST_DRAFT_RECOVERY_INTERRUPT="$moment" VMD_TEST_DRAFT_RECOVERY_PAGED="$paged" VMD_TEST_READ_ONLY_SOURCE="$source_mode" VMD_TEST_CASE=tab-save-retry run_native_test 45 "$recovery_dir/Keep.md" || result=$?
  [[ "$result" == "$expected_signal" ]]
  if [[ "$moment" != idle ]]; then
    [[ "$(cat "$recovery_dir/第一份.md")" == '第一份草稿。' ]]
    printf '第一份已保存后的外部更新。\n' > "$recovery_dir/第一份.md"
  fi
  if [[ "$moment" == rename ]]; then
    [[ "$(cat "$recovery_dir/第二份另存.md")" == '第二份草稿。' ]]
  fi
  if [[ "$conflict" == 1 ]]; then
    printf '外部进程改写后的磁盘原文。\n' > "$recovery_dir/只读报价单.md"
  fi
  VMD_TEST_DRAFT_RECOVERY_DIR="$recovery_dir/session" VMD_TEST_DRAFT_RECOVERY_EXPECT="$moment" VMD_TEST_DRAFT_RECOVERY_CONFLICT="$conflict" VMD_TEST_DRAFT_RECOVERY_PAGED="$paged" VMD_TEST_CASE=draft-recovery-restore run_native_test 45
  [[ ! -e "$recovery_dir/session/session.json" ]]
  if [[ "$conflict" == 1 ]]; then
    [[ "$(cat "$recovery_dir/只读报价单.md")" == '外部进程改写后的磁盘原文。' ]]
  else
    [[ "$(head -1 "$recovery_dir/只读报价单.md")" == '待保存的采购报价单。' ]]
    [[ "$(cat "$recovery_dir/第二份另存.md")" == '第二份草稿。' ]]
  fi
done
grid_fixture="$scratch/documents/Grid.md"
printf 'Keep x.\n' > "$grid_fixture"
python3 desktop/tests/grid_fixture.py "$grid_fixture.xlsx"
VMD_TEST_CASE=grid run_native_test 60 "$grid_fixture"
table_focus_fixture="$scratch/documents/Table Focus.md"
cat > "$table_focus_fixture" <<'MARKDOWN'
# Cell navigation

| First column | Second column | Third column |
| --- | --- | --- |
| Alpha |  | Charlie |
| Delta | Echo | Foxtrot |
MARKDOWN
VMD_TEST_CASE=table-focus run_native_test 45 "$table_focus_fixture"
formula_fixture="$scratch/documents/Purchase Quote.md"
cat > "$formula_fixture" <<'MARKDOWN'
| Item | Amount | Discount |
| --- | --- | --- |
| Tea | 1200 | 0 |
MARKDOWN
VMD_TEST_PLUGINS="$scratch/studio-navigation-plugins" VMD_TEST_CASE=studio-navigation run_native_test 60 "$formula_fixture"
VMD_TEST_PLUGINS="$scratch/studio-editing-plugins" VMD_TEST_CASE=studio-editing run_native_test 45 "$formula_fixture"
VMD_TEST_PLUGINS="$scratch/formula-plugins" VMD_TEST_CASE=grid-formula-plugin run_native_test 60 "$formula_fixture"
style_fixture="$scratch/documents/Styles.md"
printf 'Keep x.\n' > "$style_fixture"
VMD_TEST_CASE=style-book run_native_test 60 "$style_fixture"
publication_fixture="$scratch/documents/Publication.md"
printf 'Keep x.\n' > "$publication_fixture"
VMD_TEST_CASE=publishing run_native_test 60 "$publication_fixture"
structure_fixture="$scratch/documents/Document Structure.md"
printf 'Keep x.\n' > "$structure_fixture"
VMD_TEST_CASE=structure-edit run_native_test 45 "$structure_fixture"
professional_fixture="$scratch/documents/Professional Edit.md"
printf 'Keep x.\n' > "$professional_fixture"
VMD_TEST_CASE=professional-edit run_native_test 45 "$professional_fixture"
unified_fixture="$scratch/documents/Unified Edit.md"
printf 'Keep x.\n' > "$unified_fixture"
VMD_TEST_CASE=unified-edit run_native_test 45 "$unified_fixture"
VMD_TEST_CASE=paged-edit run_native_test 45 "$paged_fixture"
VMD_TEST_CASE=paper run_native_test 45 "$review_fixture"
VMD_TEST_CASE=wysiwyg run_native_test 45 "$review_fixture"
VMD_TEST_CASE=tracked-deletion run_native_test 45 "$review_fixture"
paged_review="$scratch/documents/Paged Review.md"
printf 'Keep x.\n' > "$paged_review"
VMD_TEST_CASE=paged-review run_native_test 45 "$paged_review"
for tracking in 0 1; do
  return_fixture="$scratch/documents/Review Return $tracking.md"
  cat > "$return_fixture" <<'MARKDOWN'
# VHTTPD

`vhttpd` is a standalone application runtime built on `veb`.

It is no longer a PHP app server.
The runtime is becoming a protocol and execution host:

- `php-worker` for external PHP application execution
MARKDOWN
  VMD_REVIEW_RETURN_TRACKING="$tracking" VMD_TEST_CASE=review-return run_native_test 45 "$return_fixture"
done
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

Plain baseline workflow.

Mixed `app.php` after.

混合中文 workflow 保持文字对齐。

## Heading freeze

Ordinary prose with several words, a stable insertion point, and enough material to wrap onto another visual line. The paragraph keeps going so it wraps even in a wider window. More text for the wrapped part of the layout, ending with **Wrap target**.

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
  MARKDOCX_SEMANTIC_HELPER="$semantic_helper" MARKDOCX_SEMANTIC_DIR="$scratch/semantic-index" \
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
VMD_TEST_CASE=memory-budget VMD_MEMORY_ROUNDS="${VMD_MEMORY_ROUNDS:-4}" VMD_MEMORY_FIXTURES="$memory_workspace" \
  run_native_test 180 "$memory_workspace" "$memory_workspace/Start.md"

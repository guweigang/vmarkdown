#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 4 || "$(uname -s)" != Darwin ]]; then
  printf 'Usage: %s /path/to/v /path/to/ui /path/to/document.md /path/to/results\n' "$0" >&2
  exit 2
fi
export VMD_BENCHMARK_COMPILER="$(command -v "$1")"
ui_dir="$(cd "$2" && pwd)"
document="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"
mkdir -p "$4"
output="$(cd "$4" && pwd)"
cd "$(dirname "$0")/.."

scratch="$(mktemp -d /tmp/vmd-perf.XXXXXX)"
trap 'rm -rf "$scratch"' EXIT
app="$scratch/VMarkdown-Desktop.app"
cat > "$scratch/v-perf" <<'COMPILER'
#!/usr/bin/env bash
exec "$VMD_BENCHMARK_COMPILER" -d desktop_perf "$@"
COMPILER
chmod +x "$scratch/v-perf"
bash desktop/build-macos.sh "$scratch/v-perf" "$ui_dir" "$app" >"$output/build.log" 2>&1
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.vmarkdown.desktop-benchmark' "$app/Contents/Info.plist"
codesign --force --sign - "$app" >>"$output/build.log" 2>&1
binary="$app/Contents/MacOS/VMarkdown-Desktop"

if [[ -d "$(dirname "$document")/assets" ]]; then
  ln -s "$(dirname "$document")/assets" "$scratch/assets"
fi
{
  printf 'Plain typing sample.\n\n'
  cat "$document"
} >"$scratch/Plain.md"
{
  printf 'Complex [reference][vmd-benchmark-reference] with suffix.\n\n'
  cat "$document"
  printf '\n\n[vmd-benchmark-reference]: https://example.com/vmd-benchmark\n'
} >"$scratch/Complex.md"

{
  printf 'Complex [reference.][vmd-benchmark-reference] with suffix.\n\n'
  cat "$document"
  printf '\n\n[vmd-benchmark-reference]: https://example.com/vmd-benchmark\n'
} >"$scratch/ReferenceLabel.md"

{
  printf 'Complex [**reference.**][vmd-benchmark-reference] with suffix.\n\n'
  cat "$document"
  printf '\n\n[vmd-benchmark-reference]: https://example.com/vmd-benchmark\n'
} >"$scratch/FormattedReference.md"

{
  sw_vers
  "$VMD_BENCHMARK_COMPILER" version
  system_profiler SPHardwareDataType | awk '/Model Name:|Chip:|Memory:/ {print}'
  wc -c "$document" "$scratch/Plain.md" "$scratch/Complex.md" | awk '{sub(".*/","",$2); print $1, $2}'
} >"$output/environment.txt"
{
  sysctl -n hw.model
  printf 'Base commit: %s\n' "$(git rev-parse --short HEAD)"
  if [[ -n "$(git status --porcelain)" ]]; then printf 'Build includes working-tree changes.\n'; fi
} >>"$output/environment.txt"

printf 'scenario,event,queue_ms,handler_ms,to_frame_ms,full_previews,frame,full_preview_ms,enqueue_elapsed_ms,after_handler_ms,coalesced_ms,appkit_draw_ms,draw_to_frame_ms,capture_delivery_ms,editor_drawn,native_line\n' >"$output/samples.csv"
run() {
  local mode="$1" scenario="$2" fixture="$3" count="$4" interval="$5"
  printf 'Running %s\n' "$scenario" >&2
  local attempt
  for attempt in 1 2 3; do
    if VMD_PERF_MODE="$mode" VMD_PERF_DOCUMENT="$fixture" VMD_PERF_COUNT="$count" \
        VMD_PERF_INTERVAL_MS="$interval" "$binary" >"$scratch/round.csv" 2>"$scratch/round.log"; then
      cat "$scratch/round.log" >>"$output/native.log"
      break
    fi
    cat "$scratch/round.log" >>"$output/native.log"
    if [[ "$attempt" == 3 ]] || ! grep -q 'capture calibration failed before timing any event' "$scratch/round.log"; then
      cat "$scratch/round.log" >&2
      return 1
    fi
    printf 'Retrying capture calibration before any event was timed
' >&2
  done
  awk -F, -v mode="$mode" -v label="$scenario" -v count="$count" '
    $1 == mode && NF == 16 { $1 = label; print; completed++ }
    END { if (completed != count) exit 1 }
  ' OFS=, "$scratch/round.csv" >>"$output/samples.csv"
}

count="${VMD_PERF_TYPING_COUNT:-90}"
rounds="${VMD_PERF_QUEUE_ROUNDS:-0}"
queue_scope="${VMD_PERF_QUEUE_SCOPE:-all}"
if ((rounds > 0)); then
  for ((round=1; round<=rounds; round++)); do
    variants=(full split)
    if [[ "${VMD_PERF_NATIVE_LINE_TRIAL:-0}" == 1 ]]; then variants=(split native); fi
    if ((round % 2 == 0)); then variants=("${variants[1]}" "${variants[0]}"); fi
    for variant in "${variants[@]}"; do
      full=0
      body=1
      if [[ "$variant" == full ]]; then full=1; fi
      if [[ "$variant" == native ]]; then body=0; fi
      VMD_PERF_FULL_EDIT_REFRESH="$full" VMD_PERF_BODY_EDIT_REFRESH="$body" run plain "plain-25Hz-$variant-$round" "$scratch/Plain.md" "$count" 40
      if [[ "$queue_scope" == all ]]; then
        VMD_PERF_FULL_EDIT_REFRESH="$full" VMD_PERF_BODY_EDIT_REFRESH="$body" run reference-label "reference-label-25Hz-$variant-$round" "$scratch/ReferenceLabel.md" "$count" 40
      fi
    done
  done
else
  for ((i=0; i<${VMD_PERF_OPEN_RUNS:-25}; i++)); do
    run open open "$document" 1 0
  done
  run plain plain-12.5Hz "$scratch/Plain.md" "$count" 80
  run plain plain-25Hz "$scratch/Plain.md" "$count" 40
  run complex complex-isolated "$scratch/Complex.md" "${VMD_PERF_ISOLATED_COUNT:-30}" 350
  run complex complex-12.5Hz "$scratch/Complex.md" "$count" 80
  run complex complex-25Hz "$scratch/Complex.md" "$count" 40
  run reference-label reference-label-isolated "$scratch/ReferenceLabel.md" "${VMD_PERF_ISOLATED_COUNT:-30}" 350
  run reference-label reference-label-12.5Hz "$scratch/ReferenceLabel.md" "$count" 80
  run reference-label reference-label-25Hz "$scratch/ReferenceLabel.md" "$count" 40
  run reference-label formatted-reference-isolated "$scratch/FormattedReference.md" "${VMD_PERF_FALLBACK_COUNT:-6}" 350
fi

python3 - "$output" <<'PY'
import csv
import math
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

output = Path(sys.argv[1])
groups = defaultdict(list)
with (output / 'samples.csv').open() as f:
    for row in csv.DictReader(f):
        groups[row['scenario']].append(row)
lines = ['| Scenario | Samples | Queue P95 (ms) | Handler P50 / P95 (ms) | To frame P50 / P95 / max (ms) | Full preview builds | Full preview P95 (ms) | Events sharing a frame |',
         '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |']

def stats(rows, key):
    data = sorted(float(row[key]) for row in rows)
    return statistics.median(data), data[math.ceil(len(data) * 0.95) - 1], data[-1]

for name, samples in groups.items():
    _, queue, _ = stats(samples, 'queue_ms')
    work50, work95, _ = stats(samples, 'handler_ms')
    frame50, frame95, maximum = stats(samples, 'to_frame_ms')
    builds = sum(int(row['full_previews']) for row in samples)
    _, parse95, _ = stats(samples, 'full_preview_ms')
    if name.startswith(('plain-', 'complex-', 'reference-label-')) and builds != 0:
        raise SystemExit(f'{name} unexpectedly took the full preview path {builds} times')
    if name.startswith('formatted-reference-') and any(int(row['full_previews']) == 0 for row in samples):
        raise SystemExit(f'{name} did not take the full preview path for every key')
    shared = 0 if name == 'open' else sum(n for n in Counter(row['frame'] for row in samples).values() if n > 1)
    lines.append(f'| {name} | {len(samples)} | {queue:.1f} | {work50:.1f} / {work95:.1f} | {frame50:.1f} / {frame95:.1f} / {maximum:.1f} | {builds} | {parse95:.1f} | {shared} |')
(output / 'summary.md').write_text('\n'.join(lines) + '\n')
print('\n'.join(lines))
phases = ['| Scenario | Handler to frame P95 (ms) | Waiting for later edits in same frame P95 | Last handler to AppKit draw P95 | Draw to WindowServer frame P95 | Frame to capture callback P95 | Native-line edits |',
          '| --- | ---: | ---: | ---: | ---: | ---: | ---: |']
for name, samples in groups.items():
    fields = ('after_handler_ms', 'coalesced_ms', 'appkit_draw_ms', 'draw_to_frame_ms', 'capture_delivery_ms')
    values = [stats(samples, key)[1] for key in fields]
    native_lines = sum(int(row['native_line']) for row in samples)
    if '-native-' in name and native_lines == 0:
        raise SystemExit(f'{name} did not exercise the native-line path')
    phases.append(f'| {name} | ' + ' | '.join(f'{value:.1f}' for value in values) + f' | {native_lines} |')
(output / 'frame-phases.md').write_text('\n'.join(phases) + '\n')
print('\n'.join(phases))
PY

#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || "$(uname -s)" != Darwin ]]; then
  printf 'Usage on macOS: %s /path/to/Desktop.zip /path/to/EmbeddingGemma.gguf\n' "$0" >&2
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
scratch="$(mktemp -d /tmp/vmd-semantic-package.XXXXXX)"
app_pid=
cleanup() {
  if [[ -n "$app_pid" ]]; then
    kill "$app_pid" 2>/dev/null || true
    wait "$app_pid" 2>/dev/null || true
  fi
  rm -rf "$scratch"
}
trap cleanup EXIT

ditto -x -k "$1" "$scratch"
app="$scratch/VMarkdown-Desktop.app"
codesign --verify --deep --strict "$app"
test -x "$app/Contents/MacOS/vmarkdown-semantic"
test -z "$(find "$app" -iname '*.gguf' -print -quit)"

home="$scratch/home"
cache="$scratch/cache"
workspace="$scratch/workspace"
mkdir -p "$home" "$cache" "$workspace"
# Place the externally supplied model in the initial picker directory under
# a different name from the app's default. There is no saved model or index.
model="$cache/EmbeddingGemma.gguf"
ln "$2" "$model" 2>/dev/null || cp "$2" "$model"
printf '# Recipes\n\nBanana bread with walnuts.\n' > "$workspace/Recipes.md"
for ((passage = 1; passage <= 40; passage++)); do
  printf '\nRecipe %s includes a different mix of flour, butter and fruit.\n' "$passage" >> "$workspace/Recipes.md"
done
printf '# Network links\n\n海底光缆承载全球互联网流量。\n' > "$workspace/Optics.md"

swiftc -module-cache-path "$scratch/swift-cache" "$root/desktop/tests/semantic-package.swift" -o "$scratch/verify"
env -i PATH=/usr/bin:/bin HOME="$home" CFFIXED_USER_HOME="$home" VMARKDOWN_SEMANTIC_DIR="$cache" \
  "$app/Contents/MacOS/VMarkdown-Desktop" "$workspace" "$workspace/Recipes.md" > "$scratch/app.log" 2>&1 &
app_pid=$!
if ! "$scratch/verify" "$app_pid" "$cache" "$model"; then
  cat "$scratch/app.log" >&2
  exit 1
fi
databases=("$cache/"*.sqlite)
test "${#databases[@]}" -eq 1
test "$(sqlite3 "${databases[0]}" 'SELECT count(*) FROM documents')" -eq 2

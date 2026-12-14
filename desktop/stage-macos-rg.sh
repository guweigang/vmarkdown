#!/usr/bin/env bash
set -euo pipefail

binary_dir="$1"
license_dir="$2"
script_dir="$(cd "$(dirname "$0")" && pwd)"
lock="$script_dir/ripgrep.lock"
version="$(head -n 1 "$lock")"
case "$(uname -m)" in
  arm64) target=aarch64-apple-darwin ;;
  x86_64) target=x86_64-apple-darwin ;;
  *) printf 'Unsupported macOS architecture for ripgrep.\n' >&2; exit 1 ;;
esac
name="ripgrep-$version-$target"
digest="$(awk -v target="$target" '$1 == target { print $2 }' "$lock")"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
archive="${VMD_RIPGREP_ARCHIVE:-$scratch/$name.tar.gz}"
if [[ -z "${VMD_RIPGREP_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location \
    "https://github.com/BurntSushi/ripgrep/releases/download/$version/$name.tar.gz" \
    --output "$archive"
fi
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 --check
tar -xzf "$archive" -C "$scratch" "$name/rg" "$name/COPYING" "$name/LICENSE-MIT" "$name/UNLICENSE"
mkdir -p "$binary_dir" "$license_dir"
install -m 755 "$scratch/$name/rg" "$binary_dir/rg"
cp "$scratch/$name/COPYING" "$scratch/$name/LICENSE-MIT" "$scratch/$name/UNLICENSE" "$license_dir/"
codesign --force --sign - "$binary_dir/rg"
"$binary_dir/rg" --version

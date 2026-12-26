#!/usr/bin/env bash

prepare_ui_module() {
  local source_dir="$1" module_dir="$2/ui"
  local section source_file
  mkdir -p "$module_dir"
  # The pinned V predates v.mod subdirs. Keep the original paths for native
  # headers and resources, and expose the V files at the module root.
  cp -R "$source_dir/." "$module_dir"
  # Apply fixes to the staging copy while the checkout still needs them.
  local patch_dir ui_patch
  patch_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if (cd "$module_dir" && git apply --unidiff-zero --check "$patch_dir/ui-html-scan.patch" 2>/dev/null); then
    (cd "$module_dir" && git apply --unidiff-zero "$patch_dir/ui-html-scan.patch")
  fi
  for ui_patch in "$patch_dir/ui-appkit-subtree-edit.patch" "$patch_dir/ui-textview-baseline.patch"; do
    (cd "$module_dir" && git apply "$ui_patch")
  done
  for section in core appkit uikit windows linux; do
    for source_file in "$module_dir/$section/"*.v; do
      [[ -f "$source_file" ]] || continue
      ln -s "$section/${source_file##*/}" "$module_dir/${source_file##*/}"
    done
  done
  sed '/^[[:space:]]*subdirs:/d' "$source_dir/v.mod" >"$module_dir/v.mod"
}

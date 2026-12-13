#!/usr/bin/env bash

prepare_ui_module() {
  local source_dir="$1" module_dir="$2/ui"
  local section source_file
  mkdir -p "$module_dir"
  # The pinned V predates v.mod subdirs. Keep the original paths for native
  # headers and resources, and expose the V files at the module root.
  cp -R "$source_dir/." "$module_dir"
  for section in core appkit uikit windows linux; do
    for source_file in "$module_dir/$section/"*.v; do
      [[ -f "$source_file" ]] || continue
      ln -s "$section/${source_file##*/}" "$module_dir/${source_file##*/}"
    done
  done
  sed '/^[[:space:]]*subdirs:/d' "$source_dir/v.mod" >"$module_dir/v.mod"
}

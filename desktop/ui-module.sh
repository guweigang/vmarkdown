#!/usr/bin/env bash

prepare_ui_module() {
  local source_dir="$1" module_dir="$2/ui"
  local section source_file
  local pinned=765ff3dc4f543a30fe1f1e1f7963c7ee4bb5c21c
  if [[ -e "$source_dir/.git" ]]; then
    local revision
    revision="$(git -C "$source_dir" rev-parse HEAD)" || return 1
    if [[ "$revision" != "$pinned" ]]; then
      printf 'Expected vlang/ui %s, found %s. See desktop/README.md.\n' "$pinned" "$revision" >&2
      return 1
    fi
  fi
  mkdir -p "$module_dir"
  # The pinned V predates v.mod subdirs. Keep the original paths for native
  # headers and resources, and expose the V files at the module root.
  cp -R "$source_dir/." "$module_dir"
  # Apply fixes to the staging copy while the checkout still needs them.
  local patch_dir ui_patch
  patch_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for ui_patch in "$patch_dir/ui-html-scan.patch" "$patch_dir/ui-appkit-subtree-edit.patch" "$patch_dir/ui-textview-baseline.patch" "$patch_dir/ui-auxiliary-window.patch" "$patch_dir/ui-table-width.patch" "$patch_dir/ui-paragraph.patch" "$patch_dir/ui-grid.patch" "$patch_dir/ui-table-gap.patch" "$patch_dir/ui-inline-format.patch" "$patch_dir/ui-passive-view.patch" "$patch_dir/ui-image-sizing.patch" "$patch_dir/ui-image-wrap.patch" "$patch_dir/ui-paragraph-font.patch" "$patch_dir/ui-studio-search.patch" "$patch_dir/ui-transition-resize.patch"; do
    # Archives lack Git metadata. Require each fix to apply or already be present.
    if (cd "$module_dir" && git apply --unidiff-zero --check "$ui_patch" 2>/dev/null); then
      (cd "$module_dir" && git apply --unidiff-zero "$ui_patch") || return 1
    elif ! (cd "$module_dir" && git apply --unidiff-zero --reverse --check "$ui_patch" 2>/dev/null); then
      printf 'Incompatible vlang/ui source for %s. Use %s.\n' "${ui_patch##*/}" "$pinned" >&2
      return 1
    fi
  done
  for section in core appkit uikit windows linux; do
    for source_file in "$module_dir/$section/"*.v; do
      [[ -f "$source_file" ]] || continue
      ln -s "$section/${source_file##*/}" "$module_dir/${source_file##*/}"
    done
  done
  sed '/^[[:space:]]*subdirs:/d' "$source_dir/v.mod" >"$module_dir/v.mod"
}

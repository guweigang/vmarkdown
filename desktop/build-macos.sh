#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  printf 'Usage: %s /path/to/v /path/to/ui /path/to/MarkDocX.app\n' "$0" >&2
  exit 2
fi

compiler="$1"
ui_dir="$(cd "$2" && pwd)"
app_path="$3"
root="$(cd "$(dirname "$0")/.." && pwd)"

if [[ "$(uname -s)" != Darwin || "${ui_dir##*/}" != ui || ! -f "$ui_dir/v.mod" || "$app_path" != /*.app ]]; then
  printf 'Use macOS, a checkout named ui, and an absolute .app output path.\n' >&2
  exit 2
fi
if [[ "$compiler" == */* ]]; then
  compiler="$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")"
fi

cd "$root"
# Keep the SDK used to build separate from the minimum runtime version.
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-15.0}"
resources_tmp="$(mktemp -d)"
trap 'rm -rf "$resources_tmp"' EXIT
source desktop/ui-module.sh
prepare_ui_module "$ui_dir" "$resources_tmp/modules"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' desktop/Info.plist)"
binary="$app_path/Contents/MacOS/$executable"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
# Production builds embed the changelog used by the About page.
bash desktop/charts/build.sh "$resources_tmp/Charts.o"
chart_link="$resources_tmp/Charts.o -L$(xcrun --show-sdk-path)/usr/lib/swift -L/usr/lib/swift -Wl,-rpath,/usr/lib/swift"
studio_flags=(-ldflags "$chart_link")
case "${MDX_STUDIO_ENGINE:-scintilla}" in
  scintilla)
    studio_dir="$resources_tmp/scintilla-build"
    (cd "$resources_tmp/modules/ui" && patch -p1 < "$root/desktop/scintilla/ui.patch")
    MDX_TEST_FLAG="" MDX_OBJECT=Studio.o bash desktop/scintilla/build.sh "$studio_dir"
    studio_flags=(-d studio_sci -ldflags "$chart_link $studio_dir/Studio.o $studio_dir/libSci.a -lc++ -framework CoreText")
    for lib in scintilla lexilla; do
      cp "$studio_dir/$lib/License.txt" "$app_path/Contents/Resources/$lib-License.txt"
    done
    ;;
  textkit) ;; # rollback without downloading the native code editor
  *) echo 'Unknown MDX_STUDIO_ENGINE' >&2; exit 2 ;;
esac
"$compiler" -prod -cc clang -d swift_charts ${studio_flags[@]+"${studio_flags[@]}"} -path "$resources_tmp/modules|@vlib|@vmodules" -o "$binary" desktop
release_heading="$(awk '/^## \[/{print; exit}' CHANGELOG.md)"
if [[ -z "$release_heading" ]] || ! LC_ALL=C grep -aFq -- "$release_heading" "$binary"; then
  printf 'The packaged executable does not contain the changelog release heading.\n' >&2
  exit 1
fi

linked_minimum="$(xcrun vtool -show-build "$binary" |
  awk '$1 == "minos" { print $2 }')"
if [[ -z "$linked_minimum" ||
      "$(printf '%s' "$linked_minimum" | sed -E 's/(\.0)+$//')" != "$(printf '%s' "$MACOSX_DEPLOYMENT_TARGET" | sed -E 's/(\.0)+$//')" ]]; then
  printf 'Unexpected macOS deployment target. Requested %s, linked %s.\n' \
    "$MACOSX_DEPLOYMENT_TARGET" "${linked_minimum:-unknown}" >&2
  exit 1
fi

mermaid_archive="${VMD_MERMAID_ARCHIVE:-$resources_tmp/mermaid-12.4.1.tgz}"
if [[ -z "${VMD_MERMAID_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location \
    https://registry.npmjs.org/mermaid/-/mermaid-12.4.1.tgz --output "$mermaid_archive"
fi
printf '%s  %s\n' '451500a73f3f24f6c973ba489dd12cdefa393511d14c3425037b5ba022a34dd6' "$mermaid_archive" | shasum -a 256 --check
mermaid_resources="$app_path/Contents/Resources/mermaid"
mkdir -p "$mermaid_resources"
tar -xOzf "$mermaid_archive" package/dist/mermaid.min.js >"$mermaid_resources/mermaid.min.js"
tar -xOzf "$mermaid_archive" package/LICENSE >"$mermaid_resources/LICENSE"
cp desktop/mermaid/index.html desktop/mermaid/render.js "$mermaid_resources/"

highlight_archive="${VMD_HIGHLIGHT_ARCHIVE:-$resources_tmp/cdn-assets-11.12.0.tgz}"
if [[ -z "${VMD_HIGHLIGHT_ARCHIVE:-}" ]]; then
  curl --fail --silent --show-error --location \
    https://registry.npmjs.org/@highlightjs/cdn-assets/-/cdn-assets-11.12.0.tgz --output "$highlight_archive"
fi
printf '%s  %s\n' 'b8a006d30f45afe783072569f3d69c5b60c0e7b9ca28cd474e12f2584e2a3bd9' "$highlight_archive" | shasum -a 256 --check
highlight_resources="$app_path/Contents/Resources/highlight"
mkdir -p "$highlight_resources"
tar -xOzf "$highlight_archive" package/highlight.min.js >"$highlight_resources/highlight.min.js"
tar -xOzf "$highlight_archive" package/LICENSE >"$highlight_resources/LICENSE"
cp desktop/highlight/tokens.js "$highlight_resources/"

npm ci --prefix share --ignore-scripts --no-fund --no-audit
bash desktop/stage-share.sh "$app_path"
bash desktop/stage-macos-scripts.sh "$compiler" "$app_path" "$resources_tmp/scripts"
bash desktop/stage-macos-agent.sh "$compiler" "$app_path" "$resources_tmp/scripts"
bash desktop/stage-macos-semantic.sh "$compiler" "$app_path" "$resources_tmp/semantic"

cp assets/MarkDocX.icns assets/markdocx.png "$app_path/Contents/Resources/"
bash desktop/stage-macos-rg.sh "$app_path/Contents/MacOS" "$app_path/Contents/Resources/ripgrep"
cp desktop/Info.plist "$app_path/Contents/Info.plist"
source desktop/macos-version.sh
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $short_version" \
  -c "Add :CFBundleVersion string $build_version" \
  -c "Add :LSMinimumSystemVersion string $linked_minimum" "$app_path/Contents/Info.plist"
bash desktop/finder/build.sh "$compiler" "$app_path" "$resources_tmp/finder"
codesign --force --sign - "$app_path" >&2
printf '%s\n' "$app_path"

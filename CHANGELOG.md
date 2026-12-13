# Changelog

All notable changes to vmarkdown are documented here. The project follows
[Semantic Versioning](https://semver.org/); before `1.0.0`, minor releases may
still refine public APIs with migration notes in this file.

## [Unreleased]

### Desktop

- Fixed `Tab` after pressing `Enter` at the end of a heading in Edit mode.
  The caret stays in the new paragraph without creating an indented code block.
- Pressing `Enter` twice at the end of an indented code block in Edit mode
  returns the caret to a new paragraph after the block.

## [0.3.1] - 2026-12-13

### Desktop

- In Edit mode, `Tab` and `Shift+Tab` indent and outdent list items, moving
  their nested lists with them. Pressing `Enter` on an empty nested item
  returns to the parent level.
- Fixed unnecessary period escaping when saving rendered edits. Version
  numbers such as `0.3.0` and sentence-ending periods stay as typed in the
  Markdown source.
- Renamed the macOS desktop bundle to `VMarkdown-Desktop.app` and its release
  archives to `VMarkdown-Desktop-macos-<arch>.zip`. The menu bar and window titles
  now use VMarkdown.
- Opening a standalone file shows its containing folder in the file tree and
  highlights the file. In an open workspace, switching tabs keeps the workspace
  root and expands and scrolls to the active file when it is inside that root.
  For a file outside the workspace, **Show in File Tree** switches the tree to
  its containing folder and highlights it.

## [0.3.0] - 2026-12-13

### Desktop preview

- Introduced VMD for macOS, with Markdown tabs, recent files, a directory tree,
  and a resizable outline and review panel.
- Added rendered editing, reading, and syntax-highlighted source views.
  Document navigation and mode switches synchronize the caret.
- Added GitHub-style alerts, footnotes, task checkboxes, table editing, images,
  Mermaid, and code highlighting. The reading view supports checking off tasks,
  undoing changes, and proposing task changes during review.
- Added comments, replies, underline and block marks, and tracked replacements.
  Source shows the accepted Markdown while reviewers exchange pending changes.
- Added native macOS regression coverage for opening a file, switching
  languages, and editing, undoing, saving, and reopening a mixed Markdown file.

### Terminal preview

- Added the heading outline, with keyboard and mouse navigation.
- Switched the interface, Markdown styling, search highlights, and overlays to
  the terminal's ANSI palette and default foreground and background.
- Kept the active view, help, and quit visible in compact footers.
- Improved help and footnote shortcuts for shifted and full-width input,
  including the Shift+Enter sequence reported by macOS Terminal.
- Fixed jumping to the document end while a search result was active.

## [0.2.0] - 2026-11-21

### Added

- Opt-in GitHub-style alerts and numbered footnotes, with typed AST nodes and
  support across Markdown, HTML, and terminal renderers.
- A `--github` preset for `preview`, `terminal`, `markdown`, `html`, and `ast`
  that enables alerts and footnotes together.
- Footnote navigation in Terminal view. Click a reference or press `Enter` to
  follow it. Use `Backspace`, `Shift+Enter` where supported, or click the
  definition number to return to the originating reference. Repeated and nested
  jumps preserve their own return positions.
- Independent opt-in switches for highlighting, insertion marks, superscripts,
  subscripts, blank-line preservation, and spoilers. In Terminal view, press
  `z` to reveal or hide spoilers.
- Prebuilt Linux x64 and Linux ARM64 CLI archives in the release matrix.

### Changed

- Updated the bundled Markdown parser and HTML renderer to upstream md4c 0.6.0.

### Fixed

- `w` and `b` move through punctuation and rendered footnote markers in the
  terminal preview.
- Restored Markdown parsing compatibility with V 0.5.2.

### Compatibility

- Existing CommonMark, GFM, and default parse options retain their previous
  settings. The new extensions are opt-in, including through `--github`.
- The decoder reads VMDA v1 through v5. The encoder chooses the oldest version
  that represents the document. Alerts require v2, footnotes v3, the four new
  inline styles v4, and blank-line preservation or spoilers v5.
- In GFM tables, escape literal pipes as `\|`, including in Wiki-link labels.
  When spoilers and tables are enabled together, md4c reserves `||` for
  spoilers. Write an empty cell as `| |` in that mode.
- With subscripts enabled, strikethrough uses double tildes (`~~text~~`).

## [0.1.0] - 2026-09-12

This release establishes the first documented library contract for the typed,
source-aware Markdown engine. It contains all changes made after `v0.0.6`.

### Added

- Explicit CommonMark and GFM dialects plus opt-in wiki-link, LaTeX-math, and
  underline AST nodes.
- Public source spans, UTF-8 source coordinates, AST traversal, queries,
  validated rewrites, composable lint rules, and atomic lint fixes.
- Versioned VMDA v1 binary decoding, stable structural identities, semantic
  identities, chunk planning, and incremental in-memory ingest.
- Structured public errors and configurable resource budgets for parsing,
  validation, decoding, rendering, transformations, linting, and ingest.
- External-module API contract tests and a 723-example structural conformance
  gate covering CommonMark, GFM features, and supported md4c extensions.
- Mouse-wheel navigation and clickable view tabs in the interactive terminal
  preview, with real-PTY regression coverage.
- A static project website describing the library and terminal editor.

### Changed

- Markdown parsing now rejects invalid UTF-8 instead of allowing native parser
  behavior to leak through the public contract.
- Application-assembled ASTs can use checked rendering, encoding, identity,
  traversal, transformation, and ingest boundaries before consuming data.
- Markdown rendering has broader semantic round-trip coverage for nested block
  structures, tables, links, images, code spans, and fenced code blocks.

### Hardened

- Text parsing, binary decoding, AST validation, and direct HTML rendering have
  bounded defaults and reject negative limits.
- VMDA decoding rejects malformed envelopes, non-canonical varints, invalid
  enums, trailing bytes, invalid UTF-8, and resource-budget violations.
- Terminal output sanitizes untrusted control sequences by default.

### Compatibility

- The persisted binary format remains VMDA version 1.
- `parse()` retains the established GFM-oriented defaults; use
  `parse_with_dialect()` when an explicit dialect contract is required.
- Non-fallible AST methods remain fast paths for parser-produced or already
  validated documents. Checked variants are intended for application-built
  ASTs.

[Unreleased]: https://github.com/guweigang/vmarkdown/compare/v0.3.1...master
[0.3.1]: https://github.com/guweigang/vmarkdown/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/guweigang/vmarkdown/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/guweigang/vmarkdown/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/guweigang/vmarkdown/compare/v0.0.6...v0.1.0

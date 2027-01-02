# Changelog

Changes to MarkDocX and the `vmarkdown` engine are documented here. The project follows
[Semantic Versioning](https://semver.org/); before `1.0.0`, minor releases may
still refine public APIs with migration notes in this file.

## [0.8.0] - 2027-01-02

- Inspect document variables and trace dependent text, formulas and charts.
- Design reusable templates with validated fields, conditional paragraphs and repeating rows.
- Map Excel, CSV and JSON data into new documents and preview local connection refreshes before applying them.
- Let Agent and VJSX request data comparisons and refreshes under user control.
- Add Finder integration, MDocX thumbnails and Quick Look previews.
- Refine native selection, focus, drag and drop, undo and redo on macOS.

## [0.8.0-rc.2] - 2027-01-02

- Extend Select All across rendered prose blocks while preserving cell and code editing scopes.
- Keep clipboard and history actions local when a macOS field editor owns focus.
- Add native text command comparisons against NSTextView.

## [0.8.0-rc.1] - 2027-01-02

- Freeze document data, template design, file mapping, refresh and automation for release testing.
- Clarify when Agent should request a new input file instead of refreshing the linked source.

## [0.8.0-alpha.7] - 2027-01-02

- Request local connection checks, comparisons, refresh previews and template filling from Agent Q&A or VJSX. File selection and commit remain interactive.

## [0.8.0-alpha.6] - 2027-01-02

- Add Finder document icons, Markdown and MDX default editor actions and a sandboxed Quick Look preview extension.

## [0.8.0-alpha.5] - 2027-01-02

- Keep optional local file connections for generated MDocX documents. Preview and confirm refreshes with header matching, edit protection and undo.

## [0.8.0-alpha.4] - 2027-01-02

- Map local Excel, CSV and JSON records to template fields and repeating rows. Validate before previewing recalculated results and saving an independent MDocX.

## [0.8.0-alpha.3] - 2027-01-02

- Design validated fields, conditional paragraphs and repeating detail rows in the document inspector. Keep reusable MDocX templates in a local library.

## [0.8.0-alpha.2] - 2027-01-02

- Fill document variables together, preview formula changes and generate an independent MDocX without overwriting the source or copying reviews, history or macros.

## [0.8.0-alpha.1] - 2027-01-02

- Edit text, number and monetary variables from View → Document Data. Link an existing value to selected text or a data cell.
- Recompute affected built-in formulas and charts as one undoable edit. Preserve the current values in Markdown and MDocX and reject ambiguous or manually changed targets.

## [0.7.0] - 2027-01-01

- Inspect documents and verify calculations with the Agent. Preview proposed changes to text, tables and charts before applying them.
- Share AI proposals in MDocX or online, compare reviewer opinions and keep final decisions with the author.
- Build presentations and interactive charts from document data with VJSX extensions.
- Protect the original text and selection when switching back to the app resets a pending Pinyin composition to ABC.
- For Apple Silicon on macOS 15 or later. This build is ad hoc signed and has not been notarized. See desktop/RELEASE_070.md for upgrade and rollback instructions.

## [0.7.0-rc.2] - 2027-01-01

- Restore macOS review regression coverage after the addition of the AI proposals section. No document format changes.

## [0.7.0-rc.1] - 2027-01-01

### MarkDocX 0.7.0 RC1

- Ask the Agent to inspect document objects, trace formula inputs and propose changes across text, tables and charts. Review evidence and diffs before applying selected edits.
- Use VJSX extensions for custom blocks, presentations and data-bound charts. Adjust series, themes and axes from the inspector.
- Keep AI proposals in MDocX, collect reviewer opinions in returned copies or optional online review, and resolve disagreements as the author.
- Navigate batch review with arrow keys, Space and Tab. Disputed items start unchecked. Late votes on other proposals survive undo and redo.
- This Apple Silicon candidate requires macOS 15 or later. It is ad hoc signed and not notarized. Back up originals before testing. See desktop/RELEASE_070.md.

## [0.6.0] - 2026-12-31

### Desktop

- Edit plugins and macros in Scintilla with code folding, bracket matching,
  Pinyin composition and independent undo histories for each script.

- Open and edit Markdown without signing in. Save a separate MDocX package with
  images, layout, review history and macros, or check compatibility before exporting Markdown.
- Use the account button to pair this Mac through a browser, manage shared links
  and sign out. Device credentials move to Keychain. Account photos and nicknames sync with the web profile.
- Collect browser comments in the review sidebar, reply and resolve discussions.
  Review proposed changes from returned MDocX and Word files before applying them.
- Preview AI edits before acceptance and keep local editing available offline.

- Use the new MarkDocX icon on macOS and Windows and in the About window.
- Switch between continuous and paged editing in the main window. Set paper size,
  margins, headers, footers, and page numbering, and export PDF with document links
  and bookmarks.
- Format paragraphs with a ruler and style inspector. Use document templates,
  automatic numbering, tables of contents, captions, and cross-references.
- Navigate revisions and discussion threads from the review sidebar. Filter and
  preview revisions, accept or reject them in batches, and undo or redo decisions.
- Use a per-tab read-only switch, save drafts while closing multiple tabs, and
  recover drafts after an interrupted session.
- Edit tables across pages, with row and column selection, range moves, fill handles,
  formula diagnostics, and dependency navigation. A click on an insertion point
  uses the live viewport so scrolling cannot redirect it to a neighboring row.
- Develop plugins in a dedicated Plugin Studio. Record macros, edit steps and
  parameters visually, start from business templates, and step through macros.
- Stream semantic indexing progress and improve the handling of background index
  updates.

### Core and terminal

- Create new files atomically without overwriting existing files, and preserve
  document position more reliably when editing in the terminal preview.

## [0.5.0] - 2026-12-17

### Desktop

- Added local semantic workspace search for supported Markdown and plain-text
  files. Select an EmbeddingGemma GGUF in Settings. The macOS package includes
  the helper. The model is downloaded and selected separately.
- Build and update the SQLite index in the background. Indexing resumes after
  restart, reuses vectors for an unchanged model moved to a different path,
  and runs queued queries when the index is ready. Settings can reveal the
  workspace index in Finder.
- Added web page import with Defuddle and asynchronous loading of remote
  images. Pages that require verification can be opened in the browser.
- Added local JavaScript and TypeScript plugins through vjsx. Plugins can
  query the Markdown AST and apply a batch of edits in one undo step. The
  plugin editor provides host API completion, type checking, and navigation
  to errors in installed plugins.
- Unified text, caret, selection, and mouse hit testing around the same line
  layout on macOS. Activating blocks keeps text in place, and caret blinking
  leaves the surrounding content stable.
- Improved compact review tabs and standardized the English labels
  **Revisions** and **Track Changes**. The VMarkdown menu includes a CLI
  download link.
- Desktop releases are available for Apple Silicon and Intel Macs running
  macOS 15 or later. Windows CLI releases continue.

### Terminal preview

- Search accepts Chinese and other UTF-8 text. Matches highlight the correct
  display cells, including wide characters.

## [0.4.1] - 2026-12-15

### Desktop

- Reduced document memory use by evicting inactive preview layouts, bounding
  undo and asset caches, and returning unused heap pages after idle on macOS
  and Windows. Closed documents release their native editor resources.
- Limited an individual Markdown file opened in Desktop to 8 MiB and the
  number of open tabs to 32. The file tree loads directories on demand and
  evicts collapsed and least-recently-used branches.
- Large outlines mount only visible and nearby rows. The full scrollbar range
  and heading navigation remain available.
- Fixed opening empty Markdown documents and closing macOS event observers
  with the window.
- On Windows, paint the document in one buffered viewport to prevent
  overlapping text during fast scrollbar drags. Improved dark menus and
  scrollbars, file-tree navigation, review cards, and search highlight painting.
- Fixed transparent images, Mermaid rendering, Unicode filenames and saves,
  and local file links on Windows.

### Terminal preview

- Fixed a Windows crash when converting legacy Chinese encodings before saving.
- Undo and redo keep changed lines rather than copying the entire document.
  Insert sessions still undo in one step. The history holds up to 200 changes
  within an 8 MiB budget.
- Bounded the return history for repeatedly following footnotes.

## [0.4.0] - 2026-12-15

### Terminal preview

- Fixed Esc leaving Insert mode when the terminal delivers it together with
  the preceding text. The input still undoes as one insert session.
- Speed up large-document editing by drawing directly from visible source lines
  and writing only changed terminal rows. Reuse unchanged block rendering and
  source mapping when rebuilding the preview.

### Desktop

- Added a Windows x64 desktop package with Windows-specific toolbars, menus,
  and file-tree icons. Fixed document text visibility in the Windows interface.
- Reduced redundant Win32 redraws by preserving unchanged control positions and
  stacking order and painting the backdrop only where it can show through.
- macOS desktop packages require macOS 15.0 or later. Download
  `VMarkdown-Desktop-macos-arm64.zip` for Apple Silicon (M-series) or
  `VMarkdown-Desktop-macos-x64.zip` for Intel Macs.
- Added an About VMarkdown page in English and Simplified Chinese with the app
  version, release date, and `© Bullsoft.org` footer. Returning from About keeps
  the current document and its unsaved edits.
- Added workspace search powered by ripgrep, bundled with the macOS and
  Windows packages. Open it from the search button beside New Tab or with
  `Command+Shift+F` on macOS and `Ctrl+Shift+F` on Windows and Linux. Results
  are grouped by file and include unsaved edits.
- Use `Up` and `Down` to select a result, `Enter` to jump to it, and `Esc` to
  close the search panel.
- Opening a result keeps the current Edit, Read, or Source mode, scrolls to
  the match, and highlights it in the document.
- Keywords are highlighted in result excerpts in both light and dark themes,
  with a separate outline for the result selected by the keyboard.
- Fixed file-tree double-clicks that could crash the app or move the tree root
  to the selected file's parent folder. Opening a nested file keeps the root
  already shown in the tree and reuses the file's tab if it is already open.
- In Edit, click anywhere on a text row to place the caret. Clicking the
  blank space before or after the text places it at the start or end of the
  row. On macOS, activating a row keeps the text aligned, including headings,
  inline code, and wrapped paragraphs.
- Aligned inline code with the surrounding heading and body text on macOS.
- Edit undo and redo now work across block changes, including typing and
  creating list items. Use `Command+Z` and `Command+Shift+Z` on macOS or
  `Ctrl+Z` and `Ctrl+Y` or `Ctrl+Shift+Z` on Windows and Linux.
- With Track Changes on, deleted text stays visible in place with a red
  strikethrough while the change is pending. Accept removes it from the
  Markdown and Reject restores its regular appearance.
- Improved Enter handling in lists, block quotes, and code blocks.
  Press Enter on an empty final line of a fenced or indented code block to
  return to the surrounding text. Pressing Tab after leaving a heading keeps the
  caret in the new paragraph. These edits preserve the document's line endings.
- Fixed the Copy button on fenced code blocks in Edit and Read, including
  blocks farther down the document. The copied text retains its indentation.
- Isolated Markdown edits reparse and reflow the affected blocks using the
  document structure. On macOS, consecutive typing updates the text and caret
  before refreshing the outline and document counts.
- Read mode lays out large documents around the visible area, prepares nearby
  pages while scrolling, and evicts off-screen layouts from a bounded cache.

### Branding

- Updated the desktop About page and project artwork to pair the folded-paper
  M icon with the VMarkdown wordmark. The project site uses the new M icon.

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

[0.4.0]: https://github.com/guweigang/vmarkdown/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/guweigang/vmarkdown/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/guweigang/vmarkdown/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/guweigang/vmarkdown/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/guweigang/vmarkdown/compare/v0.0.6...v0.1.0

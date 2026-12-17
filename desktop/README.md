# VMarkdown for macOS

## Download

**VMarkdown-Desktop releases are available for macOS 15.0 or later.** Download the ZIP for your Mac
from [GitHub Releases](https://github.com/guweigang/vmarkdown/releases), then
unzip it and open `VMarkdown-Desktop.app`.

- **Apple Silicon (M-series)** — `VMarkdown-Desktop-macos-arm64.zip`
- **Intel** — `VMarkdown-Desktop-macos-x64.zip`

## Using VMarkdown

The native file picker can open several Markdown documents. Use the glass tabs
at the top to switch files. On macOS, Command-T creates a blank tab and
Command-W closes the current tab. Use Ctrl-T and Ctrl-W on Windows and Linux.
Ctrl-Tab selects the next tab and Ctrl-Shift-Tab selects the previous tab.
Command-O opens existing files and Command-S saves on macOS. Use Ctrl-O and
Ctrl-S on Windows and Linux. Tabs show **Unsaved** when modified, and closing
an unsaved tab asks for confirmation. Saving preserves the file's encoding
and refuses to overwrite changes made by another process.

Use **File → Open Folder** (Command-Shift-O) to browse a folder in the left
sidebar. Expand a subfolder to load its contents. Click a Markdown or text file
to open it or switch to its existing tab. Use **View → Toggle Files** to hide or
restore the sidebar. Hidden files are omitted, and other file types are shown
with disabled rows.

- **Edit** (Command-1) uses the rendered view and lets you edit the text of a
  rendered block in place. Edits that cross Markdown delimiters and blocks
  without a reliable source mapping can be made in Source.
- **Read** (Command-2) displays the current document, including unsaved
  edits. Click a heading in the outline or text in the document to position the
  caret for the next switch to Edit or Source. Click a local Markdown link such
  as `file://README.md` to open the file relative to the current document in a
  tab. If the file already has a tab, VMarkdown switches to it.
- **Source** (Command-3) edits the original Markdown with syntax highlighting
  and line numbers. The three views share the document and caret position.

In **Edit**, undo with **Command-Z** on macOS or **Ctrl-Z** on Windows and
Linux. Redo with **Command-Shift-Z** on macOS or **Ctrl-Y** or **Ctrl-Shift-Z**
on Windows and Linux. This also works when an edit moves the caret to another
block, such as pressing Enter to add a list item.

Select text in Edit to show **Bold**, **Italic**, **Underline**,
**Strikethrough**, **Inline Code**, and **Copy**. Use Command-B, Command-I,
Command-U, Command-Shift-X, and Command-E for formatting on macOS. Use Ctrl
in place of Command on Windows and Linux. Underline writes `<u>…</u>` to the
document.

In Edit, type a Markdown heading, list, or quote marker followed by a space at
the start of a paragraph to enter that block. Return after a heading opens a
paragraph. Return continues a list or quote, and Return on the empty
continuation leaves it. To enter fenced code, type the opening fence with an
optional language and press Return. Return on the final empty line of a closed
fence resumes prose. The arrow keys cross editable Markdown block boundaries.

In Edit, hover over a GFM table to reveal the **Table** button in its top-right
corner. Place the caret in a cell to choose the row and column for insertion
or deletion. New cells are blank and ready to edit. The header row and at
least one column are required.

Use the outline button to hide or show the sidebar. Drag its divider to resize
it, or double-click the divider to restore the default width. The adjacent
copy button copies the document as plain text. In Read mode, click a footnote
number to follow it and use **↶ Reference** (Command-[) to return.

Edit and Read modes show Markdown images from absolute paths, paths relative to
the Markdown file, and HTTP(S) URLs. They also render GitHub alerts and
footnotes. Read and Edit share an allowlist for raw HTML formatting,
including `<cite>`, links, lists, tables, and images. Use `<center>` or
`<p align="center">` around a standalone image to center it. Unsupported HTML
fragments display as text. VMarkdown drops unsupported attributes, including
inline styles and event handlers.

Read and Edit show Mermaid diagrams using the Mermaid.js renderer bundled
with the macOS app. A diagram that fails to render is displayed as a code block.

Code fences with a recognized language use syntax highlighting in Read and
Edit. VMarkdown reuses the editor highlighter and bundles Highlight.js for additional
languages such as PHP, C, and SQL.

Use **Appearance** to choose Light, Dark, or Follow System. Use **Language**
to choose English, Simplified Chinese, or Follow System. Both choices default
to Follow System and are remembered between launches.

## Web import and local plugins on macOS

Use **File → Import Web Page…** to fetch an HTTP or HTTPS page. Defuddle and
LinkeDOM extract the article in the bundled vjsx helper. The result opens in a
new unsaved Edit tab. Pages that require a browser session, client-side
rendering, or a challenge may require opening the original link in your browser.
When VMarkdown recognizes a verification page, it shows **File → Open Import
Link in Browser** and leaves the current tabs intact.

Use **Plugins → Install Local Plugin…** and select the bundled **链接工具.js**
or the TypeScript version **链接工具.ts**. Open **Plugins → 链接工具** in any document tab to count links.
With Track Changes off, the same menu can normalize link labels. A command
that applies changes opens Edit mode, where Command-Z undoes the whole batch.

**Plugins → Plugin Development…** opens the bundled TypeScript template or an existing script. TypeScript drafts get completion and clickable diagnostics from the bundled host declarations. Trial runs show messages and proposed edits before applying anything to the document.

The [local plugin contract](plugins.md) documents stable plugin and command
IDs, declared capabilities, versioned AST queries, and snapshot-bound edit
batches. **生成目录.js** is also bundled.

## Workspace search

Open **Search Workspace** from the tab bar, or press Command-Shift-F on macOS
and Ctrl-Shift-F on Windows or Linux. **Text Search** finds literal matches,
including unsaved edits. **Semantic Search** ranks passages in saved files
using a locally installed EmbeddingGemma model. Click a result or select it
with the arrow keys and press Enter to highlight the passage in the current
Read or Edit mode.

The macOS Desktop package includes the local semantic search helper. In the search
panel select **Semantic Search** and open **Settings…**.
**Download models on Hugging Face** opens the
[EmbeddingGemma GGUF file directory](https://huggingface.co/unsloth/embeddinggemma-300m-GGUF/tree/main).
Download your preferred `.gguf` file and select it with **Choose Model…**.
For development, build the [native helper](../bench/semantic/README.md) and
use `VMARKDOWN_SEMANTIC_HELPER` or `VMARKDOWN_SEMANTIC_MODEL` to override the
helper or default model at launch.

The index uses the Open dialog's Markdown and plain-text extensions
(`.md`, `.markdown`, `.mdown`, `.mkd`, and `.txt`, regardless of case).
It scans the workspace folder and its subfolders, skipping hidden entries
and symbolic links. Opening one file without a workspace uses its containing
folder. The search panel and Settings show the scope.

The status bar reports progress while the first scan builds a local SQLite
index. Enter a semantic query during the scan to run it as soon as the index
is ready. Saves, renames and deletions update the index in the background.
Unchanged passages reuse their embeddings. Select the GGUF's new location in
Settings to reuse its index after moving the model file. The work stays on
the device.

The [BM25 follow-up benchmark](../bench/semantic/README.md#bm25-follow-up-and-decision)
records the ranking trade-offs and why Desktop keeps its current search modes.

## Review prototype

Save the Markdown before starting a review. Use **Review → Set Reviewer
Name** to set the name shown in new entries for this session.

Drag across text in Read mode to reveal **Copy**, **Underline**, **Mark
Block**, **Comment**, and **Suggest** near the selection. Underline marks the
selected text and Mark Block marks the complete blocks touched by the selection.
Both are saved as review entries and have a **Locate** action in Review.
Replacement suggestions require a selection that maps to a contiguous
editable range in Markdown.

- The Review panel has separate **Changes**, **Comments**, and **Marks** views.
  Use **Reply** on a change or comment to discuss that item in its own card.
  Accepting or rejecting a change preserves its replies.
- Command-click a marked passage in Edit or Read to reveal its card.
  Repeat the click to cycle through overlapping cards.
- Select text in Edit, Read, or Source and choose **Add Comment** (Option-Command-M).
  Use **Locate** in the review panel to return to its original text.
- Select rendered text in Edit or Read and choose **Suggest Replacement**
  (Option-Command-R). This adds a review entry. Source and the Markdown on disk
  show the accepted version. **Accept** writes the replacement immediately.
- On a saved document, enable **Track Changes** next to the document mode buttons
  or from the Review menu.
  Edit keeps your compatible pending changes visible throughout the document.
  Revisit a suggested passage to refine it. **Accept** applies it to Markdown
  and **Reject** closes it without applying it. Read and Source show the
  accepted text. Source is read-only while tracking is enabled.
  The same Undo and Redo shortcuts apply to pending changes while editing.
- Exchange the Markdown and its adjacent `<name>.md.review.json` together.
  **Review → Refresh Document and Review Records** reads the exchanged records
  and refreshes a clean Markdown buffer.
  An ambiguous anchor asks for relocation, and a changed target blocks acceptance.

The JSON file is a prototype transport. The `ReviewStore` interface supplies
load and conditional save. An API adapter can resolve each local document to a
shared document ID and use an opaque version token for conditional updates.

## Build

Use **Command-Shift-F** on macOS or **Ctrl-Shift-F** on Windows and Linux to
search the current workspace or the containing folder of a standalone file.
Results are grouped by file. Selecting a result opens its tab, keeps the current
view mode, and highlights the match. Unsaved tabs in the workspace are searched
from memory.
Search is literal and case-sensitive. Desktop packages for macOS and Windows
include ripgrep. A direct development build can also use `rg` on PATH.

The macOS build and CI use V 0.5.3 at the revision in
[`.v-version`](../.v-version) and vlang/ui
`e48e1a328f4a82eb617dde71e12e0aefd5292ecb`. The macOS scripts prepare a
temporary flat copy of the UI module for this compiler.

From the repository root:

```sh
git clone https://github.com/vlang/ui.git /tmp/ui
git -C /tmp/ui checkout e48e1a328f4a82eb617dde71e12e0aefd5292ecb
git clone https://github.com/guweigang/vjsx.git /tmp/vjsx
git -C /tmp/vjsx checkout 9debb93068ab9be5d7aae2a75ab7e0e5adf9d711
export VMD_VJSX_DIR=/tmp/vjsx
desktop/build-macos.sh /path/to/v /tmp/ui /tmp/VMarkdown-Desktop.app
open /tmp/VMarkdown-Desktop.app
```

The build downloads and verifies Mermaid.js 12.4.1 and Highlight.js 11.12.0
from npm. For an offline build, set `VMD_MERMAID_ARCHIVE` and
`VMD_HIGHLIGHT_ARCHIVE` to the absolute paths of `mermaid-12.4.1.tgz` and
`cdn-assets-11.12.0.tgz`. The packaged renderers run locally.
The build also verifies Defuddle 0.19.13 and LinkeDOM 0.18.12 from npm and
compiles the vjsx helper with QuickJS. Use `VMD_DEFUDDLE_ARCHIVE`,
`VMD_LINKEDOM_ARCHIVE`, and `VJS_QUICKJS_PATH` to supply the pinned archives
and an already prepared QuickJS checkout offline. For the language service
declarations, set `VMD_TYPESCRIPT_ARCHIVE` to `typescript-5.9.3.tgz`. Node.js
is unnecessary for building or running either helper mode.

CMake builds the bundled semantic helper from pinned llama.cpp and PollyTree
sources. For an offline build, set `VMD_LLAMA_ARCHIVE` and
`VMD_SEMANTIC_BRIDGE_DIR` to local copies of the pinned archive and bridge
sources. The build verifies their checksums.

Before publishing, run the semantic package regression in a macOS GUI session
with Accessibility access. It extracts the release ZIP into a fresh directory
and uses a separately supplied GGUF to test model selection, indexing and
navigation from a search result.

```sh
bash desktop/test-macos-semantic-package.sh VMarkdown-Desktop-macos-arm64.zip /path/to/model.gguf
```
Set `VMD_RIPGREP_ARCHIVE` to the corresponding archive listed in
`desktop/ripgrep.lock` for an offline macOS or Windows build.

The app bundle is named `VMarkdown-Desktop.app`. The menu bar and window titles
use VMarkdown.
To open a specific document at launch, pass its path to the executable inside
the bundle.

## macOS regression tests

From a logged-in macOS desktop session, run:

```sh
desktop/test-macos.sh /path/to/v /tmp/ui
```

This runs the desktop unit tests and a native smoke test that clicks **Open…**
on the welcome screen, selects a temporary Markdown file in the system picker,
and checks that VMarkdown activates its tab and renders the document. A separate native
case switches between English and Simplified Chinese through the language menu, checks
that the footer and View menu show the same mode names, and sends Command-2 in
both languages to enter Read mode. Both cases use a dedicated test bundle and
write no changes to the fixture.
The same suite checks local plugin installation, AST-generated links, a native
Command-Z, and HTTP-to-Markdown conversion into a new unsaved tab. The
`macOS desktop regressions` job uses the pinned V, vlang/ui, and vjsx revisions.

## Windows desktop development build

Windows Desktop releases are paused. The manual Windows Desktop Development
Build workflow remains available for engineering tests.

To build and test the package locally, run this from the repository root in
PowerShell 7.4 or later with the Visual Studio 2022 x64 toolchain and the pinned V and
vlang/ui revisions above:

```powershell
./desktop/build-windows.ps1 -Compiler v -UiDirectory C:\src\ui -OutputDirectory dist
```

## Linux desktop build

Use V weekly.2026.50 (`c5e0272`) or a compiler with `v.mod` subdirectory support,
the same vlang/ui revision, and its X11, EGL, and OpenGL development libraries.

```sh
v -cc clang -path '/path/to/checkouts|@vlib|@vmodules' -o VMarkdown-Desktop desktop
```

In Edit and Source, use **Home/End** for line boundaries, **Ctrl+Left/Right**
to move by word, and **Shift** with a movement key to extend the selection.
**Backspace/Delete** remove a character or the selection, and
**Ctrl+Backspace/Delete** remove by word.

These builds use the platform's available text controls and artwork. AppKit
window effects and the bundled WebKit Mermaid renderer are macOS features.

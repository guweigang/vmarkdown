# MarkDocX for macOS

## Download

**MarkDocX releases are available for macOS 15.0 or later.** Download the ZIP for your Mac
from [markdocx.app](https://markdocx.app) or [GitHub Releases](https://github.com/guweigang/vmarkdown/releases), then
unzip it and open `MarkDocX.app`.

- **Apple Silicon (M-series)** — `MarkDocX-macos-arm64.zip`
- **Intel** — `MarkDocX-macos-x64.zip`

See the [Desktop and Plugin Studio roadmap](STUDIO_ROADMAP.md) for planned editor, review and automation work.

## Quick commands and properties on macOS

Press **⇧⌘P** or click the ⌘ button to find a command. Try “PDF”, “段落” or “Excel”.
Use ↑ and ↓ to select, Return to run or Esc to dismiss. Right-click a paragraph or
table cell in Edit mode for actions at that location.

| Action | Shortcut |
| --- | --- |
| Toggle Properties | ⌥⌘I |
| Toggle Styles Pane without switching modes | ⌥⌘S |
| Paragraph & Tabs | ⌥⌘P |
| Table & Data in Edit mode | ⌥⌘T |
| Edit a local object | ⌥⌘E |

In Edit mode, select text for inline actions or open Properties for paragraph, cell
or image controls. Document tabs keep the same space across modes. Choose
View → Horizontal Ruler to enter paged editing. The ruler and Styles Pane can
remain open together. See [P1 界面精修](PRODUCT_POLISH.md) for test scenarios.

See [主窗口交互设计与验收](PRODUCT_EXPERIENCE.md) for the Chinese guide.

## Styles and templates on macOS

Choose **File → New from Template…** to start an unsaved draft with a cover
and a Chinese outline for a letter, contract, paper or technical report.
In **View → Styles Pane**, click a style to apply it or **•••** to edit its
base and inherited properties. Select **Painter** and click or drag across
body paragraphs to copy formatting once. Press Esc to cancel.
**Check** lists issues by source line. **Fix All Safe Issues** groups changes
into one undo step. See the [style and template guide](STYLE_SYSTEM.md).

## Document structure on macOS

In Edit, open **Structure** to set a heading level, number headings or add
a linked table of contents at the start of the document. Use the grip on
the right of an outline row to move a chapter and all of its children
among siblings. For an ordered list, use Tab and Shift-Tab to change levels.

Place the caret in a body paragraph to insert a caption, cross-reference,
footnote or endnote. A table caption can also be inserted from a table cell.
Use **Update All Fields** after renaming a target. Structure commands, saving
in Edit and opening print layout in Edit refresh managed fields.
See [document structure](DOCUMENT_STRUCTURE.md) for storage and scope.

For [publishing and PDF navigation](PUBLISHING.md), use **Structure** to
insert page references, lists of figures or tables and customize section
numbering and facing headers. Page fields show `PAGE` in continuous view.
Switch to paged view to see resolved numbers, dot leaders and bottom notes.
Use **Field Manager** to locate and lock individual references.

## Using MarkDocX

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
  tab. If the file already has a tab, MarkDocX switches to it.
- **Source** (Command-3) edits the original Markdown with syntax highlighting
  and line numbers. The three views share the document and caret position.

In **Edit**, undo with **Command-Z** on macOS or **Ctrl-Z** on Windows and
Linux. Redo with **Command-Shift-Z** on macOS or **Ctrl-Y** or **Ctrl-Shift-Z**
on Windows and Linux. This also works when an edit moves the caret to another
block, such as pressing Enter to add a list item.

Select text in Edit to show **Bold**, **Italic**, **Underline**,
**Strikethrough**, **Inline Code**, **Comment**, **Suggest**, and **Copy**. Use Command-B, Command-I,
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
least one column are required. Use Tab or Shift-Tab to move between cells.
Tab in the final cell adds a row. Paste a rectangular tab-separated range
with Command-V on macOS. The range must fit the existing table.

On macOS, select a cell and choose **View → Table & Data…** or use the
floating table menu. Merge from the upper left, split a merged cell, sort
the column, add a total, or set a formula such as `=B2*C2`. Row 1 is the
header. Drag the left row grips for minimum height. Use **Apply style,
height and header** to choose borders, shading and repeating page headers.
Split merged cells and convert formulas to values before sorting or
changing the row and column structure.

**File → Import Spreadsheet…** opens a new draft from the first sheet of
an XLSX file (cached values only), or a UTF-8 CSV or TSV file. See the
[table and data guide](TABLE_SYSTEM.md) for supported functions and limits.

On macOS, use **View → Edit Image, Formula or Code…** (⌥⌘E) to open the
[local editor](WYSIWYG_EDITING.md) near the caret. Select an object from
the list, then use ⌘Return to apply or Escape to cancel. Applying enters
Edit mode and creates one undo step. Edit LaTeX between dollar delimiters
or the body of a fenced code block. For standalone images, use the control
on the image to change alternative text, width or alignment. Moving the
slider fully left restores automatic width. A custom width or centering
uses HTML. Use Source for linked images and complex markup.

In macOS Edit mode, drag the blue grip on the bottom right of a standalone
image or the right edge of a table header cell. The overlay previews the size.
Release to apply, press Escape to cancel, or use ⌘Z to undo. Table sizing
works on ordinary top-level tables that fit the viewport. A GFM separator
with eight or more dashes requests eight layout points per dash, up to 1024.
This also applies to existing long separators. Restore automatic sizing by
changing the separator to three dashes, keeping any alignment colons.

In the formula editor, a local MathML preview handles common symbols,
subscripts, superscripts, fractions and square roots. Unsupported commands
and incomplete input remain editable. The preview handles up to 4096 UTF-16
code units and does not require a network connection.

Use **⌘V** in prose to import structured HTML from Word or a browser,
basic RTF emphasis, or a spreadsheet range. A regular table uses the first
row as its header. HTML images contribute only their alternative text.
CSS layout, merged cells, fonts and colors are outside the conversion.
Use **⇧⌘V** in the active text field to paste plain text.

Drop plain text onto editable prose or drop image files to reference them
after the target line. Images in the document folder use relative paths.
Other images use absolute paths and may need relinking on another Mac.
Local object edits and external drops are unavailable while tracking changes.
Switching between Edit, Read and Source carries over a mappable selection.

Use the outline button to hide or show the sidebar. Drag its divider to resize
it, or double-click the divider to restore the default width. The adjacent
copy button copies the document as plain text. In Read mode, click a footnote
number to follow it and use **↶ Reference** (Command-[) to return.

Edit and Read modes show Markdown images from absolute paths, paths relative to
the Markdown file, and HTTP(S) URLs. They also render GitHub alerts and
footnotes. Read and Edit share an allowlist for raw HTML formatting,
including `<cite>`, links, lists, tables, and images. Use `<center>` or
`<p align="center">` around a standalone image to center it. Unsupported HTML
fragments display as text. MarkDocX drops unsupported attributes, including
inline styles and event handlers.

Read and Edit show Mermaid diagrams using the Mermaid.js renderer bundled
with the macOS app. A diagram that fails to render is displayed as a code block.

Code fences with a recognized language use syntax highlighting in Read and
Edit. MarkDocX reuses the editor highlighter and bundles Highlight.js for additional
languages such as PHP, C, and SQL.

Use **Appearance** to choose Light, Dark, or Follow System. Use **Language**
to choose English, Simplified Chinese, or Follow System. Both choices default
to Follow System and are remembered between launches.

## Export to Microsoft Word on macOS

Choose **File → Export Word Document…** or search for **DOCX** with ⇧⌘P.
Review the compatibility notes, then save a separate editable copy. The
export uses the current Markdown text including unsaved edits. It leaves
the Markdown file, review history and save state alone.

Keep PNG and JPEG files inside the document's directory or a subfolder.
Remote, missing and out-of-folder images get visible placeholders. Tables
carry their current values, merged cells and repeated headers. Word keeps
left/right wrapping when the next paragraph and page width allow it.
Captioned pictures use a Word frame so the caption follows the picture.

Allow Word to update fields when opening a trusted export. Select **Update
entire table** to refresh the outline and lists of figures and tables. After
editing, select all and use **Update Field** to refresh references. Section
headers, footers, page numbers and explicit breaks are exported. Word can
reflow text. Use PDF for fixed pages. See [DOCX layout](DOCX_FIDELITY.md).

## Page layout, printing and PDF on macOS

Choose **View → Page View** (⌘4) or click **Pages** in the footer to
[switch between continuous and paged layouts](UNIFIED_EDITOR.md) in the
document window. Both layouts share the selection toolbar, table editor,
image handles, review sidebar and undo history. Press ⌘Return to insert
a page break. Double-click the upper or lower margin to edit the header or
footer. Use **View → Page Zoom** for Fit Window or 50–200% magnification.
The footer also offers zoom controls when space permits. **Two-Page Reading**
shows adjacent pages side by side. Edit returns to one page and Read restores
the spread. Zoom leaves page breaks intact. **Widow/Orphan Control** is
enabled by default and also applies to print and PDF.
See [incremental pagination](INCREMENTAL_PAGINATION.md) for details.

Choose **File → Page Layout & Print…** (⌘P) for [print preview](PRINT_LAYOUT.md).
The **Edit pages** checkbox switches modes without leaving the window.
With Track Changes enabled, print previews are read-only and show only accepted text.
Page break guides, comments and selection marks are excluded from output.

Choose A4, A3, A5, Letter or Legal, portrait or landscape. Start with normal,
narrow or wide margins, then adjust any edge in millimeters. Enter a header
or footer and click **File name**, **Page** or **Pages** to insert a field.
Choose the starting number and position or hide first-page decorations.
An explicit page field in the footer replaces automatic numbering. Valid
settings are remembered locally by path, or by tab for untitled documents.

In Edit or Source, place the caret in a paragraph and use **⌘Return** for
a manual page break. Remove the standalone `<!-- pagebreak -->` line in
Source to join the pages, or undo immediately. This command is unavailable
inside code and tables or while tracking changes.

**Export PDF…** writes the displayed PDF. **Print…** sends that document
to the macOS print dialog. Check the printer's paper and scale settings
before printing. Images unavailable when opening the preview show a placeholder.

## Web import and local plugins on macOS

Use **File → Import Web Page…** to fetch an HTTP or HTTPS page. Defuddle and
LinkeDOM extract the article in the bundled vjsx helper. The result opens in a
new unsaved Edit tab. Pages that require a browser session, client-side
rendering, or a challenge may require opening the original link in your browser.
When MarkDocX recognizes a verification page, it shows **File → Open Import
Link in Browser** and leaves the current tabs intact.

Use **Plugins → Install Local Plugin…** and select the bundled **链接工具.js**
or the TypeScript version **链接工具.ts**. Open **Plugins → 链接工具** in any document tab to count links.
With Track Changes off, the same menu can normalize link labels. A command
that applies changes opens Edit mode, where Command-Z undoes the whole batch.

**Plugins → Plugin Development…** opens a separate Plugin Studio window. Open multiple scripts with **⌘O**, switch with **Ctrl-Tab**, and close a script with **⌘W**. Closing the Studio window keeps scripts in memory for the current session. The Scripts pane manages open files and installed plugins. API includes copyable examples and the bundled declarations. Console shows the active script’s bounded console output and trial history.

Choose **Current Document** to capture the active Markdown document and selection. Switch back to that document to apply a preview, or bind again and rerun after changes. Use **⌘S** to save the script, **⌥⌘F** to replace text, **⇧⌥F** to format, and **⌘Return** to run. **⌥⌘0** toggles the inspector. **⌃⌘I** shows type information for the symbol at the cursor. TypeScript drafts get completion and clickable diagnostics from the bundled host declarations. Trial runs show messages and proposed edits before applying anything to the document.

Open **Plugins → Macro Workbench** or click the star beside the tabs to find favorites. Choose **Save as Personal Template…** in Studio to keep a reusable copy of visual steps and their defaults. For whole-document macros, choose **Batch…**, check up to 12 open documents, then review each change. Double-click to exclude a document before applying. Save and undo each document separately. See the [workbench guide](MACRO_WORKBENCH.md).

For a no-code starting point, choose **Plugins → Macro Templates**. Search by task, review the example and select **Use Template**. In Studio, choose **Debug Steps** to replay a sample run. Select any row to see its input, output, variables and condition result. **Edit This Step…** opens the matching action in the visual editor. Switch to **Current Document** and run again before applying a change. See the [template and debugging guide](MACRO_TEMPLATE_DEBUG.md).

Use **⇧⌘N** for a [document automation macro](AUTOMATION_SDK.md). The bundled **文档宏.ts** template shows how to edit headings, transform a selection, and submit comments or suggestions to Review. Each macro command declares its own read and write capabilities.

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
use `MARKDOCX_SEMANTIC_HELPER` or `MARKDOCX_SEMANTIC_MODEL` to override the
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

## Review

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
  Filter by author and status. Use the arrows to visit open items in document order.
  **Resolve** hides a comment from the document. Expand the closed discussion
  to read its replies, or **Reopen** to resume it.
- Choose **Simple** for margin indicators or **All Markup** for inline marks.
  **Original** and **Final Preview** open a read-only comparison of the saved
  text and compatible proposals by all authors. Overlaps and missing anchors
  are listed separately. Toggle Markdown to check the exact source.
- Click a card to jump to its passage. Click a marked passage in Read or
  Command-click it in Edit to reveal its card.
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
- On macOS, use **Changes → Filter** to select an author, then **Review in Batch…**.
  Inspect each original and proposal, exclude individual rows, then confirm
  **Accept** or **Reject**. Accept immediately saves the file. Missing or
  overlapping targets are excluded from acceptance. To fix a target, select
  the correct passage and choose **Relocate to Selection…** on its card.
  For insertions, place the caret in Source.
- **Undo Review** and **Redo Review** operate on up to 20 decisions per open
  tab. Each batch counts as one step. New edits or discussion can prevent
  restoring an older step. See [batch review](REVIEW_BATCH.md).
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
`765ff3dc4f543a30fe1f1e1f7963c7ee4bb5c21c`. The macOS scripts prepare a
temporary flat copy of the UI module for this compiler.

From the repository root:

```sh
git clone https://github.com/vlang/ui.git /tmp/ui
git -C /tmp/ui checkout 765ff3dc4f543a30fe1f1e1f7963c7ee4bb5c21c
git clone https://github.com/guweigang/vjsx.git /tmp/vjsx
git -C /tmp/vjsx checkout 9debb93068ab9be5d7aae2a75ab7e0e5adf9d711
export VMD_VJSX_DIR=/tmp/vjsx
desktop/build-macos.sh /path/to/v /tmp/ui /tmp/MarkDocX.app
open /tmp/MarkDocX.app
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
bash desktop/test-macos-semantic-package.sh MarkDocX-macos-arm64.zip /path/to/model.gguf
```
Set `VMD_RIPGREP_ARCHIVE` to the corresponding archive listed in
`desktop/ripgrep.lock` for an offline macOS or Windows build.

The app bundle is named `MarkDocX.app`. The menu bar and window titles
use MarkDocX.
To open a specific document at launch, pass its path to the executable inside
the bundle.

## macOS regression tests

From a logged-in macOS desktop session, run:

```sh
desktop/test-macos.sh /path/to/v /tmp/ui
```

This runs the desktop unit tests and a native smoke test that clicks **Open…**
on the welcome screen, selects a temporary Markdown file in the system picker,
and checks that MarkDocX activates its tab and renders the document. A separate native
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
v -cc clang -path '/path/to/checkouts|@vlib|@vmodules' -o MarkDocX desktop
```

In Edit and Source, use **Home/End** for line boundaries, **Ctrl+Left/Right**
to move by word, and **Shift** with a movement key to extend the selection.
**Backspace/Delete** remove a character or the selection, and
**Ctrl+Backspace/Delete** remove by word.

These builds use the platform's available text controls and artwork. AppKit
window effects and the bundled WebKit Mermaid renderer are macOS features.

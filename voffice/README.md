# voffice

A V module for generating editable DOCX files in memory. Only V standard
library modules are needed. From this checkout run `v -cc clang test voffice`.
For external programs include the parent directory of `voffice` on V's
module search path.

```v
import voffice
import os

fn main() {
    doc := voffice.Document{
        blocks: [
            voffice.Block{
                kind: .heading
                level: 1
                runs: [voffice.Run{text: '采购报告'}]
            },
        ]
    }
    bytes := voffice.export_docx(doc, voffice.Resources{})!
    os.write_file_array('report.docx', bytes)!
}
```

Document blocks follow reading order. Headings use levels 1–6. List items
address the list definitions by one-based ID. Tables require equal row
widths of 1–63 cells. Image runs use a zero-based resource index, alternative
text and positive width and height in layout pixels (96 dpi). The host
provides trusted PNG/JPEG bytes and enforces file access and size limits.
No paths or raw package parts are accepted by the writer.

## Publishing

Use `Page` for geometry in twips and section defaults. A section block
begins the next section. Header and footer templates recognize `{page}`,
`{pages}` and `{title}`. Positive bookmark IDs identify headings and
captions for reference runs. A directory block selects headings, figures
or tables. Word rebuilds the field results during an update.

Keep covered cells in the rectangular grid with empty runs. Set `across`
and `down` on the top-left cell. Overlaps, invalid sizes and hidden text
are rejected. Wrapped image runs support left and right placement. A
separate picture paragraph and its following caption form a Word frame.

## Optional export hook

`export_with_hook(doc, resources, hook)` invokes a synchronous V callback
of type `fn (string) !string`. See [model.v](model.v) for the JSON data
types. The input is a versioned snapshot of the document, including text
and external links, without the resources. The host must authorize access
before forwarding the snapshot to a script. JSON requests are limited to
8 MiB, responses to 4096 bytes. Hook and validation errors abort the export.

Example handler for a VJSX host using the desktop script helper's plugin
protocol. The host parses the request JSON and serializes the return value.

```js
function run(command, request) {
    if (request.version !== 1 || request.format !== "docx") {
        throw new Error("Unsupported export request")
    }
    const quote = request.document.blocks.some(block => block.kind === "table")
    return {
        version: 1,
        heading_color: quote ? "095BAA" : "253550",
        table_headers: "repeat"
    }
}
```

Version 1 requires the integer version field. Optional fields are
`heading_color` (six RGB hex digits without a leading #) and
`table_headers` (`repeat` or `omit`). Empty values preserve the defaults.
Only rows marked as headers can repeat. No plugin is run automatically.

import { StateField, StateEffect } from '@codemirror/state'
import { Decoration, EditorView, WidgetType } from '@codemirror/view'

const apply = StateEffect.define()
const empty = { draw: Decoration.none, atomic: Decoration.none }
export const display = StateField.define({
  create: () => empty,
  update(old, tr) {
    for (const e of tr.effects) if (e.is(apply)) return e.value
    if (!tr.docChanged) return old
    return {
      draw: old.draw.map(tr.changes),
      atomic: old.atomic.map(tr.changes),
    }
  },
  provide: (f) => [
    EditorView.decorations.from(f, (v) => v.draw),
    EditorView.atomicRanges.of((view) => view.state.field(f).atomic),
  ],
})
export const sourceView = () => apply.of(empty)

// Map only UTF-8 code point boundaries. The source remains CodeMirror's UTF-16 text.
function offsets(source) {
  const map = new Int32Array(new TextEncoder().encode(source).length + 1).fill(
    -1,
  )
  let i = 0,
    n = 0
  for (const c of source) {
    map[n] = i
    const u = c.codePointAt(0)
    n += u < 128 ? 1 : u < 2048 ? 2 : u < 65536 ? 3 : 4
    i += c.length
  }
  map[n] = i
  return map
}
class Grid extends WidgetType {
  constructor(rows, spans, from, to, raw, canEdit) {
    super()
    Object.assign(this, { rows, spans, from, to, raw, canEdit })
  }
  eq(w) {
    return (
      this.raw === w.raw && this.from === w.from && this.canEdit === w.canEdit
    )
  }
  toDOM(view) {
    const box = document.createElement('div')
    box.className = 'wide'
    const table = box.appendChild(document.createElement('table'))
    let i = 0
    this.rows.forEach((row, r) => {
      const tr = table.insertRow()
      row.forEach((label, c) => {
        const cell = tr.appendChild(document.createElement(r ? 'td' : 'th'))
        const span = this.spans[i++]
        cell.textContent = label
        if (r && label && !isNaN(Number(label.replaceAll(',', ''))))
          cell.className = 'num'
        if (
          !this.canEdit ||
          !span ||
          span.a < 0 ||
          view.state.doc.sliceString(span.a, span.b) !== label
        )
          return
        cell.tabIndex = 0
        cell.title = '编辑单元格'
        const open = () => {
          if (
            view.state.readOnly ||
            cell.firstElementChild ||
            view.state.doc.sliceString(this.from, this.to) !== this.raw
          )
            return
          const field = document.createElement('input')
          field.setAttribute(
            'aria-label',
            this.rows[0][c] + ' · 第 ' + (r + 1) + ' 行',
          )
          field.value = label
          field.style.width = Math.max(cell.clientWidth - 28, 32) + 'px'
          cell.replaceChildren(field)
          field.onkeydown = (e) => {
            e.stopPropagation()
            if (e.isComposing) return
            if (e.key === 'Escape') field.value = label
            if (['Enter', 'Escape'].includes(e.key)) {
              e.preventDefault()
              field.blur()
              view.focus()
            }
          }
          field.onblur = () => {
            const value = field.value
            cell.textContent = label
            if (
              value === label ||
              view.state.readOnly ||
              view.state.doc.sliceString(this.from, this.to) !== this.raw
            )
              return
            const insert = value.replaceAll('\\', '\\\\').replaceAll('|', '\\|')
            view.dispatch({
              changes: { from: span.a, to: span.b, insert },
              userEvent: 'input.table',
            })
            cell.textContent = value
          }
          field.focus()
          field.select()
        }
        cell.onclick = open
        cell.onkeydown = (e) => {
          if (e.key === 'Enter') open()
        }
      })
    })
    return box
  }
}

export function project(doc, result, canEdit) {
  const map = offsets(doc.toString())
  const marks = result.marks.map((m) => ({
    ...m,
    a: map[m.a] ?? -1,
    b: map[m.b] ?? -1,
  }))
  const tables = result.blocks.filter((b) => b.kind === 'table')
  const headings = result.blocks.filter((b) => /^h[1-6]$/.test(b.kind))
  const outline = [],
    draw = [],
    atomic = [],
    taken = new Set()
  function hide(a, b, widget) {
    if (a >= b) return
    const range = Decoration.replace(
      widget ? { widget, block: true } : {},
    ).range(a, b)
    draw.push(range)
    atomic.push(range)
  }
  function line(n, cls) {
    if (taken.has(n.from)) return
    taken.add(n.from)
    draw.push(Decoration.line({ class: 'md-' + cls }).range(n.from))
  }
  let end = -1,
    t = 0,
    h = 0
  for (let i = 0; i < marks.length; i++) {
    const { kind, a, b, level } = marks[i]
    if (a < 0 || b < a || a < end) continue
    const first = doc.lineAt(a),
      last = doc.lineAt(b)
    if (kind === 'table') {
      const rows = tables[t++]?.rows
      if (!rows) continue
      const cells = []
      for (const m of marks.slice(i + 1)) {
        if (
          ![
            'table_row',
            'table_cell',
            'strong',
            'emphasis',
            'strikethrough',
            'code_span',
          ].includes(m.kind)
        )
          break
        if (m.kind === 'table_cell') cells.push(m)
      }
      end = last.to
      hide(
        first.from,
        end,
        new Grid(
          rows,
          cells,
          first.from,
          end,
          doc.sliceString(first.from, end),
          canEdit,
        ),
      )
    } else if (kind === 'heading') {
      const title = headings[h++]?.text || first.text
      outline.push({ title, level, pos: a })
      line(first, 'h' + level)
      const prefix = first.text.match(/^ {0,3}#{1,6}[ \t]+/)
      if (prefix) hide(first.from, first.from + prefix[0].length)
    } else if (kind === 'blockquote' || kind === 'code_block') {
      for (let j = first.number; j <= last.number; j++) {
        const row = doc.line(j)
        line(row, kind)
        if (kind === 'blockquote') {
          const prefix = row.text.match(/^ {0,3}> ?/)
          if (prefix) hide(row.from, row.from + prefix[0].length)
        }
      }
    } else if (
      ['strong', 'emphasis', 'strikethrough', 'code_span'].includes(kind) &&
      b > a
    ) {
      const size = ['strong', 'strikethrough'].includes(kind) ? 2 : 1
      const marker = doc.sliceString(Math.max(0, a - size), a)
      if (
        marker.length === size &&
        ['**', '__', '*', '_', '~~', '\x60'].includes(marker) &&
        doc.sliceString(b, b + size) === marker
      ) {
        hide(a - size, a)
        hide(b, b + size)
      }
      draw.push(Decoration.mark({ class: 'md-' + kind }).range(a, b))
    }
  }
  for (let n = 1; n <= doc.lines; n++) {
    const row = doc.line(n)
    if (!row.length) line(row, 'gap')
  }
  return {
    outline,
    effect: apply.of({
      draw: Decoration.set(draw, true),
      atomic: Decoration.set(atomic, true),
    }),
  }
}

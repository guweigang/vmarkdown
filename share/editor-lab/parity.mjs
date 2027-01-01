import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import host from './generated/host.mjs'
const src = readFileSync('../purchase.md', 'utf8')
const variants = [
  src,
  src.replace('本次计划采购', '📦本次**计划采购**').replace('120 |', '128 |'),
  src +
    '\n### 附录\n\n含 *中文* 与 `A2`。\n\n~~~ts\nconst t = "中文"\n~~~\n\n![样品](images/a.png)\n',
]
for (const source of variants) {
  const native = JSON.parse(
    execFileSync('./generated/native', [source], { encoding: 'utf8' }),
  )
  const lines = []
  await host({ arguments: [source], print: (s) => lines.push(s) })
  const result = JSON.parse(lines.join('\n'))
  assert.deepEqual(result.blocks, native.blocks)
  const bytes = Buffer.from(source)
  assert.equal(
    result.marks.filter((m) => m.kind === 'heading').length,
    native.blocks.filter((b) => /^h/.test(b.kind)).length,
  )
  const cell = result.marks.filter((m) => m.kind === 'table_cell')[6]
  assert.equal(
    bytes.subarray(cell.a, cell.b).toString(),
    native.blocks.find((b) => b.kind === 'table').rows[1][2],
  )
  console.log('V native / WASM PASS', native.blocks.length, 'blocks')
}

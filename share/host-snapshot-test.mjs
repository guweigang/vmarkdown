import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { hostSnapshot } from './host-snapshot.mjs'

const data = readFileSync(process.argv[2])
let calls = 0
const snapshot = await hostSnapshot(data, async bytes => {
  calls++
  assert.deepEqual([...bytes.slice(0,4)], [137,80,78,71])
  return 'data:image/jpeg;base64,YQ=='
})
assert.equal(calls, 1)
assert.equal(snapshot.doc.title, '采购报告')
assert.equal(snapshot.doc.blocks.filter(b => b[0] === 'img').length, 2)
assert.equal(snapshot.missing, 0)
assert.deepEqual(snapshot.doc.blocks.find(b => b[0] === 'table')[1][1], ['纸箱','10','125','1200'])
assert.doesNotMatch(data.toString(), /请确认交付地点|法务|报价%20图|vmd-styles|review.json/)
const broken = await hostSnapshot(data, async () => { throw Error('decode') })
assert.equal(broken.missing, 2)
const invalid = async overrides => assert.rejects(hostSnapshot(Buffer.from(JSON.stringify({
  ...JSON.parse(data), ...overrides
})), async () => 'invalid'))
await invalid({version:2})
await invalid({assets:{}})
await invalid({blocks:[{kind:'html', text:'unsafe'}]})
await invalid({blocks:[{kind:'p', text:'x'.repeat(30001)}]})
await invalid({blocks:[{kind:'table', rows:[Array(51).fill('x')]}]})
const headings = ['h1', 'h2', 'h3', 'h4', 'h5', 'h6']
const outline = await hostSnapshot({
  version: 1, missing: 0, blocks: headings.map(kind => ({kind, text: '同名标题'})),
})
assert.deepEqual(outline.doc.blocks.map(([kind]) => kind), headings)
await invalid({blocks:[{kind:'h7', text:'invalid'}]})
console.log('PASS native share protocol, heading levels, resource deduplication, privacy and limits')

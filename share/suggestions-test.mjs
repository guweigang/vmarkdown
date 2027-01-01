import assert from 'node:assert/strict'
import {hostSnapshot} from './host-snapshot.mjs'
const raw = {version:1,missing:0,blocks:[{kind:'table',rows:[['数量'],['10']]},{kind:'p',text:'质保期十二个月'}]}
const a = {key:'a'.repeat(64),block:0,row:1,col:0,label:'T1.A2',quote:'10',replacement:'12'}
const b = {key:'b'.repeat(64),block:1,row:-1,col:-1,label:'L150',quote:'质保期十二个月',replacement:'质保期十八个月'}
const project = suggestions => hostSnapshot({...raw,suggestions})
assert.deepEqual((await project([a,b])).doc.suggestions,[a,b])
for(const rows of [[a,a],[{...a,row:0}],[{...b,quote:'十二'}],[{...a,ai_spec:'private'}],[{...b,block:3}]]) {
  const result = await project(rows)
  assert.equal(result.omittedSuggestions,true)
  assert.deepEqual(result.doc,(await project()).doc)
}

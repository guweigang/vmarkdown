import test from 'node:test'
import assert from 'node:assert/strict'
import {parseSelection} from './skills.mjs'
const call=args=>({function:{name:'document_data',arguments:JSON.stringify(args)}})
test('local data intents never accept a path, approval or batch',()=>{
  for(const operation of ['generate','check','refresh','compare','change'])
    assert.deepEqual(parseSelection([call({operation})]),{tool:'document_data',operation})
  for(const args of [{},{operation:'apply'},{operation:'refresh',path:'file.csv'},{operation:'change',confirm:true}])
    assert.throws(()=>parseSelection([call(args)]))
  assert.deepEqual(parseSelection([call({operation:'check'}),call({operation:'change'})]),{error:'split'})
})

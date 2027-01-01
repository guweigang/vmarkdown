import test from 'node:test'
import assert from 'node:assert/strict'
import { parseSelection } from './skills.mjs'

const call = (name, args = {}) => ({type:'function',function:{name,arguments:JSON.stringify(args)}})
const heading = call('list_headings',{level:2})
const image = call('list_objects',{kind:'image'})
const table = call('list_objects',{kind:'table',operation:'count'})

test('independent requests and ordered multi-inventory', () => {
  assert.deepEqual(parseSelection([heading]),{tool:'list_headings',level:2,operation:'list'})
  assert.deepEqual(parseSelection([image]),{tool:'list_objects',kind:'image',operation:'list'})
  const {calls}=parseSelection([heading,image,table])
  assert.deepEqual(calls.map(c=>c.kind??c.level),[2,'image','table'])
  assert.equal(calls[2].operation,'count')
  assert.deepEqual(parseSelection([]),{error:'unsupported'})
})
test('reject the entire mixed plan before granting reads', () => {
  for(const other of [image,call('read_reviews'),call('calculate',{scope:'document'}),
    call('suggest_edits',{operation:'rewrite'}),call('list_headings',{operation:'analyze'})])
    assert.deepEqual(parseSelection([image,other]),{error:'split'})
  assert.deepEqual(parseSelection(Array(7).fill(image)),{error:'split'})
  assert.throws(()=>parseSelection([image,call('list_objects',{kind:'image',file:'secret'})]))
  assert.throws(()=>parseSelection([image,call('write_file')]))
  assert.throws(()=>parseSelection([image,call('list_headings',{level:7})]))
})

test('host inventory kinds and dedicated grants stay separate', () => {
  for(const kind of ['image','chart','style','cell','math']){
    assert.deepEqual(parseSelection([call('list_objects',{kind})]),{tool:'list_objects',kind,operation:'list'})
  }
  for(const kind of ['heading','formula','review','script','source']){
    assert.throws(()=>parseSelection([call('list_objects',{kind})]))
  }
  assert.throws(()=>parseSelection([call('list_objects',{kind:'chart',state:'open'})]))
  assert.throws(()=>parseSelection([call('list_objects',{kind:'cell',address:'A1'})]))
  assert.deepEqual(parseSelection([call('list_formulas')]),{tool:'list_formulas',operation:'list'})
})

import test from 'node:test'
import assert from 'node:assert/strict'
import {proposeChanges} from './changes.mjs'
import {parseSelection} from './skills.mjs'

const input={prompt:'汇总报价并修改说明',targets:[{id:'L30',value:'待更新'},{id:'C1',kind:'dual'}],
  cells:['1200','1450','1650'].map((value,i)=>({id:'T1.D'+(i+2),column:'报价',label:'甲',value,line:11+i,deps:[]}))}
const calculation={op:'sum',ids:['T1.D']}
const sentence={id:'L30',value:'合计 {{result}}。'}
const run=(plan,extra={})=>proposeChanges({...input,...extra},body=>{
  assert.doesNotMatch(body,/1200|1450|1650/)
  return Response.json({choices:[{message:{content:JSON.stringify(plan)}}]})
})
test('grant and calculation references, never generated offsets',async()=>{
  assert.deepEqual(parseSelection([{type:'function',function:{name:'propose_changes',arguments:'{}'}}]),{tool:'propose_changes'})
  const r=await run({calculation,changes:[{...sentence,start:2,end:10},{id:'C1',theme:'forest'}]})
  assert.deepEqual(r.changes[0],{id:'L30',value:'合计 4300。'})
  assert.equal(r.changes[1].theme,'forest')
  assert.deepEqual(r.citations,['T1.D2','T1.D3','T1.D4'])
})
test('follow-up recalculates previous plan',async()=>{
  const r=await run({calculation:'previous',changes:[sentence]},{calculation:JSON.stringify(calculation)})
  assert.equal(r.changes[0].value,'合计 4300。')
})
test('decline ungrounded numbers, conflicts, missing targets and stale references',async()=>{
  for(const plan of [{changes:[sentence]},{changes:[{id:'T1.D2',value:'42'}]},
    {changes:[{id:'L31',value:'unknown'}]},{changes:[sentence,sentence],calculation},
    {changes:[sentence],calculation:'previous'},{changes:[{...sentence,id:'T1.D3'}],calculation},
    {changes:[sentence],calculation:{op:'sum',ids:['T1.F']}}]){
    assert.equal((await run(plan)).changes,undefined)
  }
})
test('new prose amounts require a request or calculated value',async()=>{
  assert.equal((await run({changes:[{id:'L30',value:'金额为 8999。'}]})).changes,undefined)
})

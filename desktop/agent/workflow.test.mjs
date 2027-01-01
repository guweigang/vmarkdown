import test from 'node:test'
import assert from 'node:assert/strict'
import {performStep,workflowStep} from './workflow.mjs'

const make=()=>({prompt:'核查报价合计，修正文稿并调整第一张图表',records:[],
  targets:[{id:'L39',value:'报价合计为 4200 元。'},{id:'C1',kind:'dual',theme:'sun'}],
  cells:['1200','1450','1650'].map((value,i)=>({id:'T1.D'+(i+2),column:'报价',label:'甲',value,stored:value,line:11+i,deps:[]}))})
const sum={op:'sum',ids:['T1.D'],field:'报价'}
const claim={paragraph:'L39',claim:'4200',result:'R1'}
const proposal={result:'R1',changes:[{id:'L39',value:'报价合计为 {{result}} 元。'},{id:'C1',kind:'lines'}]}
test('resume with immutable receipt, reject duplicated work before running it',async()=>{
  const input=make()
  input.records.push(performStep(input,'compute',sum).receipt)
  const restored=JSON.parse(JSON.stringify(input))
  let calls=0
  const next=await workflowStep(restored,body=>{
    assert.ok(body.includes('4300'))
    const fn=++calls===1?['compute',sum]:['verify_claim',claim]
    return Response.json({choices:[{message:{tool_calls:[{function:{name:fn[0],arguments:JSON.stringify(fn[1])}}]}}]})
  })
  assert.equal(calls,2)
  assert.deepEqual(next.refs,[39])
  assert.match(next.answer,/不一致/)
  restored.records.push(next.receipt)
  const result=performStep(restored,'propose',proposal)
  assert.equal(result.changes[0].value,'报价合计为 4300 元。')
  assert.deepEqual(result.citations,['T1.D2','T1.D3','T1.D4'])
  assert.equal(input.targets[0].value,'报价合计为 4200 元。')
})
test('missing field cannot silently fall back to another column',()=>{
  const input={...make(),prompt:'核对运费合计'}
  for(const field of ['运费','报价']) assert.equal(performStep(input,'compute',{...sum,field}).receipt.action,'need_data')
})
test('check target and source provenance before proposal',()=>{
  const input=make()
  input.records.push(performStep(input,'compute',sum).receipt)
  assert.equal(performStep(input,'propose',proposal).changes,undefined)
  for(const bad of [{claim:'200'},{result:'R7'},{paragraph:'L10'}])
    assert.equal(performStep(input,'verify_claim',{...claim,...bad}).receipt.action,'need_data')
  input.records.push(performStep(input,'verify_claim',claim).receipt)
  assert.equal(performStep(input,'propose',{...proposal,changes:[{id:'T1.D2',value:'{{result}}'}]}).changes,undefined)
  assert.equal(performStep(input,'finish',{}).changes,undefined)
  assert.throws(()=>performStep(input,'run_script',{}))
  assert.throws(()=>performStep({...input,records:Array(8).fill({})},'finish',{}))
})
test('a whole column and the same list of cells identify one completed aggregate',()=>{
  const input=make()
  input.records.push(performStep(input,'compute',sum).receipt)
  assert.throws(()=>performStep(input,'compute',{...sum,ids:input.cells.map(c=>c.id)}),/Already completed/)
  input.targets[0].value='报价合计为 4200 万元。'
  assert.equal(performStep(input,'verify_claim',claim).receipt.action,'need_data')
})

test('retry a rejected proposal once without replaying work or concealing an explicit request for data',async()=>{
  const input=make()
  input.records.push(performStep(input,'compute',sum).receipt)
  input.records.push(performStep(input,'verify_claim',claim).receipt)
  const invalid={...proposal,result:'R2'}
  for(const [name,args,count,expected] of [
    ['propose',proposal,2,'propose'],['propose',invalid,2,'need_data'],['need_data',{field:'运费'},1,'need_data']
  ]) {
    let calls=0
    const step=await workflowStep(input,body=>{
      if(++calls===2) assert.match(body,/重新提交一次/)
      const params=calls===1&&name==='propose'?invalid:args
      return Response.json({choices:[{message:{tool_calls:[{function:{name,arguments:JSON.stringify(params)}}]}}]})
    })
    assert.equal(calls,count)
    assert.equal(step.receipt.action,expected)
    if(args===invalid) assert.match(step.answer,/未通过校验/)
    assert.equal(input.records.length,2)
  }
})

test('continuation selects the stored proposal without generating edits',async()=>{
  const input={...make(),prior_status:'pending',remaining_ids:['T1.C2'],applied_ids:['T1.B2']}
  const result=await workflowStep(input,async body=>{
    const {messages,tools}=JSON.parse(body)
    assert.ok(tools.some(t=>t.function.name==='resume_remaining'))
    assert.deepEqual(JSON.parse(messages[1].content).priorProposal,{status:'pending',remainingCount:1,appliedCount:1})
    return {ok:true,json:async()=>({choices:[{message:{tool_calls:[{function:{name:'resume_remaining',arguments:'{}'}}]}}]})}
  })
  assert.equal(result.receipt.action,'resume_remaining')
  assert.equal(result.changes,undefined)
  assert.equal(performStep(make(),'resume_remaining',{}).receipt.action,'need_data')
  assert.throws(()=>performStep(input,'resume_remaining',{changes:[]}))
})

test('repair a paragraph mistakenly sent to inspect_cells once',async()=>{
  let n=0
  const step=await workflowStep(make(),async()=>({ok:true,json:async()=>({choices:[{message:{tool_calls:[{function:{name:'inspect_cells',arguments:JSON.stringify({ids:[n++?'T1.D2':'L39']})}}]}}]})}))
  assert.equal(n,2)
  assert.equal(step.receipt.action,'inspect_cells')
  assert.deepEqual(step.citations,['T1.D2'])
})

test('a stale address cannot terminate continuation before the model can correct it',async()=>{
  let count=0
  const input={...make(),prior_status:'pending',remaining_ids:['T9.C44']}
  const result=await workflowStep(input,async body=>{
    const {messages}=JSON.parse(body)
    assert.ok(!JSON.stringify(messages).includes('T9.C44'))
    const fn=count++===0?{name:'inspect_cells',arguments:'{"ids":["T9.C44"]}'}:{name:'resume_remaining',arguments:'{}'}
    return {ok:true,json:async()=>({choices:[{message:{tool_calls:[{function:fn}]}}]})}
  })
  assert.equal(count,2)
  assert.equal(result.receipt.action,'resume_remaining')
  assert.equal(result.changes,undefined)
})

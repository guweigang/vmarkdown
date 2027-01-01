import test from 'node:test'
import assert from 'node:assert/strict'
import {analyzeTable,executeAnalysis} from './calculate.mjs'
import {parseSelection} from './skills.mjs'

const cell=(id,value,extra={})=>({id,line:Number(id.slice(4))+9,column:'报价',label:'甲',value,stored:value,formula:'',deps:[],...extra})
const col=(...values)=>values.map((v,i)=>cell('T1.D'+(2+i),v))
const run=(cells,op='sum',ids=['T1.D'])=>executeAnalysis(cells,{op,ids})
const pair=['T1.D2','T1.D3']

test('one scoped tool grant, no model-provided data or executable formula',()=>{
  const call=args=>parseSelection([{type:'function',function:{name:'analyze_table',arguments:JSON.stringify(args)}}])
  assert.deepEqual(call({}),{tool:'analyze_table'})
  assert.throws(()=>call({formula:'=D2'}))
  assert.throws(()=>call({cells:[]}))
})
test('exact decimals, signed values, percent and rounding',()=>{
  assert.match(run(col('0.1','0.2')).answer,/ = 0\.3\*\*/)
  assert.match(run(col('1,200','1450','1650'),'average').answer,/≈ 1433\.33333333/)
  assert.match(run(col('-10','-4','2'),'spread').answer,/ = 12/)
  assert.match(run(col('10%','20%'),'average').answer,/ = 15%/)
  assert.match(run(col('1200','1650'),'change_percent',pair).answer,/ = 37\.5%/)
  assert.match(run(col('0','12'),'divide',pair).answer,/ = 0/)
  assert.match(run(col('1','0'),'divide',pair).answer,/分母为零/)
  assert.match(run(col('4','2'),'percent',pair).answer,/ = 200%/)
})
test('incomplete or unsafe selections stop before arithmetic',()=>{
  for(const ids of [[],['T1.D2'],['T1.D2','T1.D2'],['T1.D','T1.D2'],['T2.D'],['1'],[42]]) {
    assert.equal(run(col('3','4'),'sum',ids).line,0)
  }
  assert.match(run(col('1元','2天')).answer,/单位/)
  assert.match(run(col('1','')).answer,/缺少/)
  assert.match(run(col('3','4x')).answer,/无法识别/)
  assert.match(run([cell('T1.D2','3',{label:'合计'})]).answer,/汇总/)
  assert.equal(run(col(...Array(81).fill('1'))).line,0)
})
test('transitive provenance, cached results, cyclic or empty dependencies',()=>{
  const cells=[cell('T1.D2','6',{stored:'99',formula:'=C2*2',deps:['T1.C2']}),
    cell('T1.C2','3',{formula:'=B2+1',deps:['T1.B2']}),cell('T1.B2','2')]
  const a=executeAnalysis(cells,{op:'trace',cell:'T1.D2'})
  assert.deepEqual(a.citations,['T1.D2','T1.C2','T1.B2'])
  assert.match(a.answer,/缓存 99/)
  assert.equal(executeAnalysis(cells,{op:'trace',cell:'T1.D2',ids:['T1.B2']}).line,0)
  cells[2].deps=['T1.D2']
  assert.equal(run(cells).line,0)
  cells[2].value=''
  assert.deepEqual(run(cells).citations,['T1.B2'])
  cells.pop()
  assert.equal(run(cells).line,0)
})
test('selection sees metadata only, totals expand locally, supplied result ignored',async()=>{
  const cells=col('1200','1450','1650')
  cells[0].formula='=600*2'
  const result=await analyzeTable(cells,'第一张表报价合计','test',body=>{
    assert.doesNotMatch(body,/1200|1450|1650|600/)
    return Response.json({choices:[{message:{content:'{"op":"sum","ids":["T1.D"],"answer":999}'}}]})
  })
  assert.match(result.answer,/4300/)
  assert.deepEqual(result.citations,['T1.D2','T1.D3','T1.D4'])
})

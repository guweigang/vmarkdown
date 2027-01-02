import assert from 'node:assert/strict'
import {test} from 'node:test'
import {adjacentChart} from './charts.mjs'
const table=['table',[['供应商','报价','交期'],['海川','1,200','12'],['南桥','1980','6']]]
const pre=['pre','@table quotes\n{"x":"供应商","series":["报价","交期"],"kind":"dual","theme":"ocean"}']
test('legacy quote charts retain block and cell indices',()=>{
 const blocks=[['h1','采购'],table,pre]
 const before=JSON.stringify(blocks)
 const [node]=adjacentChart(blocks,2)
 assert.deepEqual(node.points.map(p=>p.value),['1200','1980','12','6'])
 assert.deepEqual(node.sources,['1,1,1','1,2,1','1,1,2','1,2,2'])
 assert.equal(JSON.stringify(blocks),before)
})
test('unrelated, malformed or ambiguous code stays readable',()=>{
 for(const text of ['plain',pre[1].replace('报价','未知'),pre[1].replace('dual','script'),pre[1]+'!',pre[1].replace('ocean','unknown')])
 assert.equal(adjacentChart([table,['pre',text]],1),undefined)
 assert.equal(adjacentChart([table,['p','gap'],pre],2),undefined)
 assert.equal(adjacentChart([['table',[['供应商','报价','报价'],['A','10','1']]],pre],1),undefined)
})

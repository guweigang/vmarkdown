module main

import json2
import vmarkdown

struct TableChartSpec {
 x string
 series []string
 kind string
 theme string
}

struct TableChartDraft {
 source string
 name string
 start int
 end int
 marker bool
 nl string
 headers []string
 numeric []int
 line int = -1
 line_end int
mut:
 selected int = -1
 fields []int
 kind string
 theme string
}

const table_charts=['grouped','lines','combo','dual','percent']
const table_palettes=['ocean','sun','forest']

fn table_chart_draft(source string,pos int,offset int) !TableChartDraft {
 cell:=visual_table_cell(source,pos) or {return error(tr(.visual_edit_source))}
 mut g:=read_grid(source,pos,cell)!
 if g.cells.len < 2 || g.spec.cols<3 || grid_has_external_calls(g.spec.formulas) || g.spec.spans.len>0 {
  return error('请选择含分类列和两列数值的普通表格 / Select a category and two numeric series')
 }
 g.calculate()!
 headers:=g.cells[0]
 mut numeric:=[]int{}
 for j,label in headers {
  if label=='' || label.runes().len>16 || headers.index(label)!=j {continue}
  mut valid:=false
  for row in g.cells[1..] {
   if row[j].trim_space()=='' {continue}
   if !vmarkdown.chart_quantity(row[j]) {valid=false break}
   valid=true
  }
  if valid {numeric<<j}
 }
 if numeric.len<2 {return error('需要两列非负数值 / Two numeric fields required')}
 mut name:=''
 index:=binding_index(source,[],{})!
 for key,table in index.tables {
  if pos>=table.start && pos<table.end {name=key break}
 }
 marker:=name==''
 if marker {
  previous:=source[..g.start].trim_space().all_after_last('\n')
  if previous.starts_with('<!-- vmd-table:') {return error('表名重复或无效 / Invalid table name')}
  mut i:=1
  for source.contains('chartTable'+i.str()) {i++}
  name='chartTable'+i.str()
 }
 mut a:=numeric[0]
 mut b:=numeric[1]
 if numeric.len>2 && a==0 {a=numeric[1] b=numeric[2]}
 mut fields:=[if a==0 {if b==1 {2} else {1}} else {0},a,b]
 mut kind:='grouped'
 mut theme:='ocean'
 mut line:=-1
 mut end:=0
 if offset>=0 {
  if marker || offset>=source.len || !source[offset..].starts_with('@table '+name) {return error(tr(.review_changed))}
  line=offset+(source[offset..].index('\n') or {return error(tr(.review_changed))})+1
  raw:=source[line..].all_before('\n').trim_right('\r')
  end=line+raw.len
  spec:=json2.decode[TableChartSpec](raw,strict:true)!
  if spec.series.len!=2 || spec.kind !in table_charts || spec.theme !in table_palettes {return error(tr(.review_changed))}
  fields=[headers.index(spec.x),headers.index(spec.series[0]),headers.index(spec.series[1])]
  if fields.any(it<0){return error(tr(.review_changed))}
  kind=spec.kind
  theme=spec.theme
 }
 return TableChartDraft{source:source,name:name,start:g.start,end:g.end,marker:marker,nl:if g.nl=='\r\n' {'\r\n'} else {'\n'},headers:headers,numeric:numeric,line:line,line_end:end,fields:fields,kind:kind,theme:theme}
}

fn (d TableChartDraft) apply_chart(pos int) !(string,int) {
 if d.source=='' || pos<d.start || pos>d.end || d.fields.len!=3 || d.kind !in table_charts || d.theme !in table_palettes {return error(tr(.review_changed))}
 for i,k in d.fields {
  label:=d.headers[k]
  if label=='' || label.runes().len>16 || d.headers.filter(it==label).len!=1 || d.fields.index(k)!=i || (i>0 && k !in d.numeric) {
   return error('请选三个不同的唯一列名 / Choose distinct, unique columns')
  }
 }
 spec:=TableChartSpec{d.headers[d.fields[0]],[d.headers[d.fields[1]],d.headers[d.fields[2]]],d.kind,d.theme}
 raw:=json2.encode(spec)
 mut edits:=[]VisualChange{}
 if d.line>=0 {
  edits<<VisualChange{d.line,d.line_end,raw}
 } else {
  if d.marker {edits<<VisualChange{d.start,d.start,'<!-- vmd-table:'+d.name+' -->'+d.nl+d.nl}}
  text:=['','','~~~mdx-chart','@table '+d.name,raw,'~~~',''].join(d.nl)
  edits<<VisualChange{d.end,d.end,text}
 }
 result,caret:=structure_edits(d.source,pos,edits)!
 tables:=component_sources(result,{'@table '+d.name:true})!
 t:=tables.tables[d.name] or {return error(tr(.review_changed))}
 mut count:=0
 for row in t.rows[1..] {
  if d.fields.any(row[it].trim_space()=='') {continue}
  count++
  label:=row[d.fields[0]]
  if label.trim_space()=='' || label.runes().len>16 {return error('分类名需要 1–16 个字符 / Invalid category')}
 }
 if count>vmarkdown.chart_category_limit || (count==0 && d.line<0) {return error('需要 1–256 行完整数据 / Select 1–256 complete rows')}
 return result,caret
}

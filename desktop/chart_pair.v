module main

import math
import ui
import json2
import vmarkdown

fn paired_colors(theme string, dark bool) []int {
 return match theme {
  'sun' {if dark {[0xffb960,0xe59afa]} else {[0xce6319,0x9148b2]}}
  'forest' {if dark {[0x91d685,0xff9c84]} else {[0x388351,0xc7563a]}}
  else {if dark {[0x50cbc2,0x90b4ff]} else {[0x08817c,0x456dce]}}
 }
}

// Both series use the same normalized space for drawing and pointer tests.
fn (mut c ComponentCanvas) paired_chart(node vmarkdown.ComponentNode,x f64,y f64,w f64) f64 {
 n:=node.points.len/2
 colors:=paired_colors(node.theme,c.ink==0xf3f6fa)
 mut values:=node.points.map(it.value.f64())
 mut peaks:=[0.0001,0.0001]
 for i,val in values { peaks[i/n]=math.max(peaks[i/n],val) }
 dual:=node.value=='dual'
 percent:=node.value=='percent'
 if !dual {peaks[0]=math.max(peaks[0],peaks[1]) peaks[1]=peaks[0]}
 for i in 0..n {
  total:=values[i]+values[n+i]
  for j in 0..2 {
   divisor:=if percent {total} else {peaks[j]*1.1}
   values[i+j*n]=if divisor==0 {0.0} else {values[i+j*n]/divisor}
  }
 }
 mut h:=c.write(node.label,x,y,w,17,true,c.ink)+12
 mut legend:=0.0
 for j in 0..2 {
  left:=x+j*w/2
  c.box(left,y+h+5,9,9,u32(colors[j]))
  caption:=node.series[j]+if dual {if j==0 {'  ←'} else {'  →'}} else {''}
  legend=math.max(legend,c.write(caption,left+14,y+h,w/2-14,12,true,c.ink))
 }
 h+=legend+10
 pad:=math.min(54.0,w*0.18)
 plot:=ui.rect(x+pad,y+h,w-2*pad,144)
 for k in 0..3 {
  yy:=plot.y+72*k
  c.box(plot.x,yy,plot.width,1,c.track)
  for j in 0..(if dual {2} else {1}) {
   amount:=peaks[j]*1.1*(1.0-0.5*k)
   label:=if percent {(100-k*50).str()+'%'} else {'${amount:.4g}'}
   c.write(label,if j==0 {x} else {plot.x+plot.width+5},yy-9,pad-3,10,false,c.muted)
  }
 }
 data:=ChartGeometry{node.value,values,[],colors}
 c.plots<<ChartPlot{plot,data,node.sources}
 c.marks<<ComponentMark{plot.x,plot.y,plot.width,plot.height,0,json2.encode(data),-1,false}
 h+=plot.height+14
 step:=plot.width/n
 if n>6 || step<50 {
  return h+c.chart_key(node,x,y+h,w,colors,values,true,plot.x,plot.width)
 }
 mut rows:=0.0
 for i in 0..n {
  left:=plot.x+i*step
  mut height:=c.write(node.points[i].label,left,y+h,step-3,11,true,c.ink)
  for j in 0..2 {
   idx:=i+n*j
   raw:=node.points[idx].value
   label:=if percent && (values[i]+values[i+n])>0 {'${values[idx]*100:.1f}%'} else if percent {'—'} else {raw}
   dy:=c.write(label,left,y+h+height,step-3,12,true,u32(colors[j]))
   c.hits<<ComponentHit{ui.rect(left,y+h+height,step-2,dy),node.sources[idx]}
   height+=dy
  }
  rows=math.max(rows,height)
 }
 return h+rows+6
}

fn (plot ChartPlot) pair_hit(u f64,v f64) ?string {
 d:=plot.data
 n:=d.values.len/2
 i:=int(u*n)
 dx:=u*n-i-0.5
 y:=1-v
 mut best:=169.0
 mut idx:=-1
 for j in 0..2 {
  if d.kind=='lines' || (j==1 && d.kind in ['dual','combo']) {
   for k in 0..n {
    if plot.frame.width/n<26 && k!=i {continue}
    a:=(u-(k+0.5)/n)*plot.frame.width
    b:=(y-d.values[j*n+k])*plot.frame.height
    if a*a+b*b<best {best=a*a+b*b idx=j*n+k}
   }
  }
 }
 if idx>=0 {return plot.sources[idx]}
 if d.kind=='lines' {return none}
 if d.kind=='grouped' {
  if math.abs(math.abs(dx)-0.175)>0.15 {return none}
  idx=if dx<0 {i} else {i+n}
  if y<=d.values[idx] {return plot.sources[idx]}
 } else if math.abs(dx)<=0.31 {
  if y<=d.values[i] {return plot.sources[i]}
  if d.kind=='percent' && y<=d.values[i]+d.values[i+n] {return plot.sources[i+n]}
 }
 return none
}

fn plot_ticks(kind string) bool {
 return kind in ['column','line','area']
}

// Number dense categories without changing the data domain. Each key entry
// retains its original series-major source index, including in sampled keys.
fn chart_indices(n int, capacity int) []int {
 count:=math.min(n,capacity)
 mut result:=[]int{cap:count}
 for i in 0..count {
  result << i*(n-1)/math.max(1,count-1)
 }
 return result
}

fn (mut c ComponentCanvas) chart_caption(text string,x f64,y f64,w f64,size f64,color u32) {
 style:=ui.TextStyle{size:size,bold:true}
 mut s:=text
 if ui.measure_text_width(s,style)>w-4 {
  runes:=s.runes()
  mut end:=runes.len
  for end>0 && ui.measure_text_width(runes[..end].string()+'…',style)>w-4 {end--}
  s=runes[..end].string()+'…'
 }
 c.marks<<ComponentMark{x,y,w,size+6,color,s,size,true}
}

fn (mut c ComponentCanvas) chart_key(node vmarkdown.ComponentNode,x f64,y f64,w f64,colors []int,values []f64,ticks bool,left f64,width f64) f64 {
 paired:=node.series.len==2
 series:=if paired {2} else {1}
 n:=node.points.len/series
 mut preferred:=144.0
 for i in 0..n {
  name_width:=ui.measure_text_width(node.points[i].label,ui.TextStyle{size:11,bold:true})
  preferred=math.max(preferred,math.min(220.0,name_width+39))
 }
 // Don't lose entries just to fit an exceptionally long category.
 columns:=math.max(math.max(1,int(w/preferred)),math.min(int(w/144),(n+7)/8))
 cell:=w/columns
 indices:=chart_indices(n,columns*8)
 mut offset:=0.0
 if ticks {
  tick_width:=ui.measure_text_width(n.str(),ui.TextStyle{size:10,bold:true})+6
  for i in chart_indices(n,math.max(1,int(width/tick_width))) {
   label:=(i+1).str()
   tw:=ui.measure_text_width(label,ui.TextStyle{size:10,bold:true})
   c.chart_caption(label,left+width*(i+0.5)/n-tw/2,y,tw+6,10,c.muted)
  }
  offset+=20
 }
 if n>indices.len {
  offset+=c.write('${indices.len} / ${n}',x,y+offset,w,11,false,c.muted)+2
 }
 for slot,i in indices {
  xx:=x+slot%columns*cell
  yy:=y+offset+(slot/columns)*42
  c.box(xx,yy,cell-8,1,c.track)
  c.chart_caption((i+1).str(),xx,yy+2,25,10,c.muted)
  c.chart_caption(node.points[i].label,xx+25,yy+2,cell-33,11,c.ink)
  for j in 0..series {
   idx:=i+j*n
   mut label:=node.points[idx].value
   if node.value=='percent' {
    label=if values[i]+values[i+n]>0 {'${values[idx]*100:.1f}%'} else {'—'}
   } else if node.xs.len>0 {label=node.xs[i]+' / '+label}
   color:=u32(colors[if paired {j} else {i%colors.len}])
   part:=(cell-8)/series
   px:=xx+j*part
   c.chart_caption(label,px,yy+19,part,11,color)
   if target:=node.sources[idx] {
    if target!='' {c.hits<<ComponentHit{ui.rect(px,yy+18,part,22),target}}
   }
  }
 }
 return offset+((indices.len+columns-1)/columns)*42+4
}

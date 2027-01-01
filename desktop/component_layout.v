module main

import math
import json2
import ui
import vmarkdown

// Local points shared by the editable view, page layout, PDF and static snapshots.
struct ComponentMark {
	x     f64
	y     f64
	w     f64
	h     f64
	color u32
	text  string
	size  f64
	bold  bool
}

struct ComponentHit {
	frame ui.Rect
	source string
}

struct ComponentCanvas {
	ink    u32
	muted  u32
	accent u32
	panel  u32
	track  u32
mut:
	binding_top bool
	plots []ChartPlot
	hits []ComponentHit
	marks  []ComponentMark
	height f64
}

fn (mut c ComponentCanvas) box(x f64, y f64, w f64, h f64, color u32) {
	if w > 0 && h > 0 { c.marks << ComponentMark{ x: x, y: y, w: w, h: h, color: color } }
}

fn (mut c ComponentCanvas) write(s string, x f64, y f64, w f64, size f64, bold bool, color u32) f64 {
	style := ui.TextStyle{ size: size, bold: bold }
	mut line := ''
	mut dy := 0.0
	for r in s.runes() {
		if line != '' && ui.measure_text_width(line + r.str(), style) > w - 3 {
			c.marks << ComponentMark{x, y + dy, w, size + 6, color, line, size, bold}
			dy += size + 6
			line = ''
		}
		line += r.str()
	}
	c.marks << ComponentMark{x, y + dy, w, size + 6, color, line, size, bold}
	return dy + size + 6
}

fn (mut c ComponentCanvas) place(nodes []vmarkdown.ComponentNode, idx int, x f64, y f64, w f64) (int, f64) {
	n := nodes[idx]
	mut next := idx + 1
	mut h := 0.0
	if n.count > 0 {
		gap := 10.0
		side := (w - gap * (n.count - 1)) / n.count
		horizontal := n.kind == 'row' && side >= 120
		for i in 0 .. n.count {
			dx := if horizontal { x + i * (side + gap) } else { x }
			dy := if horizontal { y } else { y + h }
			at, ch := c.place(nodes, next, dx, dy, if horizontal { side } else { w })
			next = at
			h = if horizontal { math.max(h, ch) } else { h + ch + gap }
		}
		return next, if horizontal { h } else { h - gap }
	}
	match n.kind {
		'title' { h = c.write(n.label, x, y, w, 17, true, c.ink) }
		'text' { h = c.write(n.label, x, y, w, 13, false, c.muted) }
		'chart' { h=c.chart(n,x,y,w) }
		'metric' {
			at := c.marks.len
			h = 10 + c.write(n.label, x + 10, y + 9, w - 20, 12, false, c.muted)
			h += c.write(n.value, x + 10, y + h, w - 20, 18, true, c.accent) + 10
			if source := n.sources[0] {
				if source != '' { c.hits << ComponentHit{ui.rect(x,y,w,h),source} }
			}
			c.marks.insert(at, ComponentMark{ x: x, y: y, w: w, h: h, color: c.panel })
		}
		else {
			h = c.write(n.label, x, y, w, 13, true, c.ink) + 6
			mut peak := 0.0
			for point in n.points { peak = math.max(peak, point.value.f64()) }
			step := w / n.points.len
			vertical := n.kind == 'columns' && step >= 56
			base := y + h
			mut top := 0.0
			if vertical {
				for i, point in n.points {
					label_height := c.write(point.value, x + i * step, base, step - 4, 12, true, c.accent)
					top = math.max(top, label_height)
				}
			}
			for i, point in n.points {
				start := y + h
				ratio := if peak > 0 { point.value.f64() / peak } else { 0.0 }
				if vertical {
					tx := x + i * step

					gy := base + top + 4
					c.box(tx, gy, step * 0.68, 72, c.track)
					c.box(tx, gy + 72 * (1 - ratio), step * 0.68, 72 * ratio, c.accent)
					lh := c.write(point.label, tx, gy + 76, step - 4, 12, false, c.muted)
					h = math.max(h, gy + 76 + lh - y)
				} else {
					t := c.write(point.label, x, y + h, w * 0.59, 12, false, c.ink)
					v := c.write(point.value, x + w * 0.61, y + h, w * 0.39, 12, true, c.accent)
					h += math.max(t, v) + 3
					c.box(x, y + h, w, 7, c.track)
					c.box(x, y + h, w * ratio, 7, c.accent)
					h += 16
				}
				if source := n.sources[i] {
					if source != '' {
						region := if vertical { ui.rect(x+i*step,base,step-2,y+h-base) } else { ui.rect(x,start,w,y+h-start-3) }
						c.hits << ComponentHit{region,source}
					}
				}
			}
		}
	}
	return next, h
}

fn component_canvas(card vmarkdown.BlockView, width f64, dark bool) ComponentCanvas {
	mut c := if dark {
		ComponentCanvas{ ink: 0xf3f6fa, muted: 0xb3c5d6, accent: 0x70dfcb, panel: 0x243a40, track: 0x384750 }
	} else {
		ComponentCanvas{ ink: 0x182d3c, muted: 0x465f6d, accent: 0x0b7069, panel: 0xe8f4f1, track: 0xe3e9ec }
	}
	_, h := c.place(card.nodes, 0, 12, 12, math.max(48.0, width - 24))
	c.height = h + 24
	if first:=c.marks[0] {
		c.binding_top = first.size==17 && first.x==12 && ui.measure_text_width(first.text,ui.TextStyle{size:17,bold:true})+148 <= width
	}
	return c
}

fn component_element(canvas ComponentCanvas, frame ui.Rect, z f64, index int, links ComponentLinks) ui.Element {
	mut children := []ui.Element{}
	for m in canvas.marks {
		r := ui.rect(m.x * z, m.y * z, m.w * z, m.h * z)
		if m.size < 0 {
			$if macos {
				name:=chart_image(m)
				if name!='' {children << ui.image('',name,r)}
			}
		} else if m.text == '' {
			children << ui.view('', r, ui.BoxStyle{ bg: m.color }, [])
		} else {
			children << ui.label('', m.text, r, ui.TextStyle{ size: m.size * z, bold: m.bold, color: m.color })
		}
	}
	if index in links.blocks {
		for j, plot in canvas.plots {
			p:=plot.frame
			children << ui.draggable_view('plot:${index}:${j}',ui.rect(p.x*z,p.y*z,p.width*z,p.height*z),ui.BoxStyle{transparent:true},[])
		}
		for i, hit in canvas.hits {
			if hit.source !in links.blocks[index].targets {continue}
			r:=hit.frame
			box:=ui.rect(r.x*z,r.y*z,r.width*z,r.height*z)
			if links.active==hit.source {
				children << ui.view('',box,ui.BoxStyle{transparent:true,border_color:0x408df5,border_left:1.5,border_top:1.5,border_bottom:1.5,border_right:1.5,radius:4},[])
			}
			children << ui.button('binding:jump:${index}:${i}:${hit.source}', '',box,ui.BoxStyle{transparent:true},ui.TextStyle{})
		}
		if links.editable {
			builtin:=links.blocks[index].builtin
   label:=if builtin {if links.zh {'图表设置'} else {'Edit chart'}} else if links.zh {'数据绑定…'} else {'Edit bindings…'}
   action:=if builtin {'chart:edit:'} else {'binding:edit:'}
			children << ui.button(action+index.str(),label,ui.rect(frame.width-119*z,if canvas.binding_top {11*z} else {frame.height-30*z},107*z,24*z),ui.BoxStyle{bg:canvas.panel,radius:6*z},ui.TextStyle{size:12*z,color:canvas.accent,align:.center})
		}
	}
	return ui.view('', frame, ui.BoxStyle{ transparent: true }, children)
}

struct ChartGeometry {
 kind string
 values []f64
 xs []f64
 colors []int
}

struct ChartPlot {
 frame ui.Rect
 data ChartGeometry
 sources []string
}

const chart_colors = [0x0b8784,0x4978ce,0xd38035,0x9659a4,0x368b54,0xc25368]

fn (mut c ComponentCanvas) chart(node vmarkdown.ComponentNode,x f64,y f64,w f64) f64 {
 if node.series.len==2 {return c.paired_chart(node,x,y,w)}
 mut h:=c.write(node.label,x,y,w,13,true,c.ink)+6
 values:=node.points.map(it.value.f64())
 colors:=if c.ink==0xf3f6fa {[0x50cbc2,0x86afff,0xffb765,0xdca3ec,0x80cc91,0xff8c9d]} else {chart_colors}
 data:=ChartGeometry{node.value,values,node.xs.map(it.f64()),colors}
 if node.value in ['pie','donut'] && values.all(it==0) {
  h+=c.write('—',x,y+h,w,15,false,c.muted)
 } else {
  plot:=ui.rect(x+5,y+h+5,w-10,100)
  c.plots<<ChartPlot{plot,data,node.sources}
  c.marks<<ComponentMark{plot.x,plot.y,plot.width,plot.height,0,json2.encode(data),-1,false}
  h+=116
 }
 if node.points.len>6 {
  return h+c.chart_key(node,x,y+h,w,colors,[],plot_ticks(node.value),x+5,w-10)
 }
 for i,p in node.points {
  start:=y+h
  c.box(x,start+6,8,8,u32(colors[i]))
  value:=if node.xs.len>0 {node.xs[i]+' / '+p.value} else {p.value}
  a:=c.write(p.label,x+14,start,(w-16)*0.58,12,false,c.ink)
  b:=c.write(value,x+14+(w-16)*0.58,start,(w-16)*0.42,12,true,c.accent)
  h+=math.max(a,b)+4
  if target:=node.sources[i] {
   if target!='' {c.hits<<ComponentHit{ui.rect(x-2,start,w+4,y+h-start-1),target}}
  }
 }
 return h
}

fn (plot ChartPlot) at(x f64,y f64) ?string {
 frame:=plot.frame
 u:=(x-frame.x)/frame.width
 v:=(y-frame.y)/frame.height
 if u<0 || u>=1 || v<0 || v>=1 {return none}
 data:=plot.data
 if data.kind in ['dual','lines','combo','grouped','percent'] {return plot.pair_hit(u,v)}
 count:=data.values.len
 mut idx:=int(u*count)
 if data.kind in ['pie','donut'] {
  dx:=(u-0.5)*frame.width
  dy:=(v-0.5)*frame.height
  radius:=math.sqrt(dx*dx+dy*dy)*2/math.min(frame.width,frame.height)
  if radius>1 || (data.kind=='donut' && radius<0.55){return none}
  mut angle:=math.atan2(dx,-dy)/(2*math.pi)
  if angle<0 {angle++}
  mut total:=0.0
  for amount in data.values {total+=amount}
  mut remaining:=angle*total
  for i,amount in data.values {
   remaining-=amount
   if remaining<0 {idx=i break}
  }
 } else {
  mut peak:=0.0001
  for val in data.values {peak=math.max(peak,val)}
  if data.kind in ['bar','column'] {
   horizontal:=data.kind=='bar'
   category:=(if horizontal {v} else {u})*count
   idx=int(category)
   extent:=if horizontal {u} else {1-v}
   // Match RectangleMark's 62% width and the shared axis padding.
   if math.abs(category-idx-0.5)>0.31 || data.values[idx]<=0 || extent>data.values[idx]/(peak*1.1) {return none}
  } else {
   mut max_x:=0.0001
   for val in data.xs {max_x=math.max(max_x,val)}
   mut best:=196.0
   idx=-1
   for i,val in data.values {
    center:=if data.xs.len>0 {data.xs[i]/(max_x*1.1)} else {(f64(i)+0.5)/count}
    dx:=(u-center)*frame.width
    dy:=(1-v-val/(peak*1.1))*frame.height
    if dx*dx+dy*dy<best {best=dx*dx+dy*dy idx=i}
   }
  }
 }
 if idx<0 {return none}
 return plot.sources[idx] or {none}
}

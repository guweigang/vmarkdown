module main

import ui

fn (app &Desktop) chart_panel_active() bool {
 if app.chart_draft.source=='' || app.chart_draft.source!=app.source {return false}
 pos:=byte_offset(app.source,app.editor_selection.caret)
 return pos>=app.chart_draft.start && pos<=app.chart_draft.end
}

fn (mut p ObjectPanel) chart_panel(d TableChartDraft) {
 p.heading('图表类型','Chart Type')
 p.row(['chart:grouped','chart:lines','chart:percent'],['分组柱','双折线','百分比堆叠'],['Grouped','Lines','100% stack'],table_charts.index(d.kind))
 p.row(['chart:combo','chart:dual'],['柱线组合','双坐标轴'],['Combo','Dual axis'],['combo','dual'].index(d.kind))
 p.heading('数据来源 · '+d.name,'Source · '+d.name)
 for i,k in d.fields {
  cn:=if d.kind=='dual' {['分类','左轴 · 柱','右轴 · 线']} else {['分类','系列一','系列二']}
  en:=if d.kind=='dual' {['Category','Left axis','Right axis']} else {['Category','Series 1','Series 2']}
  p.items<<ui.label('',p.name(cn[i],en[i]),ui.rect(13,p.y,74,31),ui.TextStyle{size:12,color:p.theme.muted_foreground})
  label:=grid_address(0,k).trim_right('1')+' · '+d.headers[k]
  p.items<<menu_caption('chart:field:'+i.str(),label,ui.rect(88,p.y,p.w-76,31),ui.BoxStyle{bg:p.theme.background,radius:7},ui.TextStyle{size:12,bold:true,color:p.theme.foreground,align:.center})
  p.y+=39
  if d.selected==i {
   for col,title in d.headers {
    if i>0 && col !in d.numeric {continue}
    if i==0 && col in d.fields[1..] && d.fields[0] !in d.numeric {continue}
    caption:=grid_address(0,col).trim_right('1')+' · '+title
    p.row(['chart:column:'+col.str()],[caption],[caption],if col==k {0} else {-1})
   }
  }
 }
 p.heading('配色主题','Color Theme')
 p.row(['chart:ocean','chart:sun','chart:forest'],['海洋','暖阳','森林'],['Ocean','Sun','Forest'],table_palettes.index(d.theme))
 for j,palette in table_palettes {
  for k,color in paired_colors(palette,desktop_is_dark()) {
   p.items<<ui.view('',ui.rect(12+p.w*(j+0.5)/3-19+20*k,p.y,18,6),ui.BoxStyle{bg:u32(color),radius:3},[])
  }
 }
 p.y+=24
 p.row(['chart:cancel','chart:apply'],['取消',if d.line<0 {'创建图表'} else {'应用'}],['Cancel',if d.line<0 {'Create'} else {'Apply'}],1)
}

fn (mut window DesktopWindow) chart_action(action string) ! {
 mut app:=window.current()
 if !app.editing_surface() || app.read_only || app.review.tracking || app.visual.pending_lines>0 || visual_has_marked_text() {return}
 key:=action.split(':')[1]
 if key in ['new','edit'] {
  mut offset:=-1
  if key=='edit' {
   if app.blocks_loading || app.block_source!=app.source {return}
   block:=app.binding_index.blocks[action.all_after_last(':').int()] or {return}
   if !block.builtin {return}
   offset=block.start
   t:=app.binding_index.tables[block.refs[0].all_after(' ')] or {return}
   app.inspect_document=false
   app.select_sidebar_tab(.properties)
   window.follow_grid_report(app.id,app.source,t.anchor,GridReportChoice{address:'A2'},none)!
  }
  pos,_:=app.table_menu_target() or {return}
  app.chart_draft=table_chart_draft(app.source,pos,offset)!
  ui.scroll_to_offset('property-scroll',0)
 } else if key=='cancel' {
  app.chart_draft=TableChartDraft{}
 } else {
  mut d:=app.chart_draft
  pos,_:=app.table_menu_target() or {return}
  if d.source!=app.source || pos<d.start || pos>d.end {return error(tr(.review_changed))}
  if key in table_charts {d.kind=key}
  else if key in table_palettes {d.theme=key}
  else if key=='field' {
   i:=action.all_after_last(':').int()
   if i !in 0..3 {return}
   d.selected=if d.selected==i {-1} else {i}
  } else if key=='column' {
   i:=d.selected
   k:=action.all_after_last(':').int()
   if i !in 0..3 || k<0 || k>=d.headers.len || (i>0 && k !in d.numeric) {return}
   old:=d.fields.index(k)
   if old>0 && i==0 && d.fields[0] !in d.numeric {return}
   if old>=0 {d.fields[old]=d.fields[i]}
   d.fields[i]=k
   d.selected=-1
  } else if key=='apply' {
   next,caret:=d.apply_chart(pos)!
   if next!=app.source {
    preview:=app.edit_preview(next)!
    app.visual.selection=VisualSelection{}
    app.table_axis_selection=none
    app.accept_visual_source(next,preview,caret)
    app.sync_visual_editor_text()
    app.refresh_visual_at_scroll()
   }
   d=TableChartDraft{}
  }
  app.chart_draft=d
 }
 ui.refresh()
}

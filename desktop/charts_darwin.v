module main

import ui
import math

#include "@VMODROOT/desktop/charts/bridge.h"
fn C.mdx_swift_plot(&char, f64, f64, voidptr, f64, f64) &char

fn chart_image(mark ComponentMark) string {
 $if swift_charts ? {
  raw:=C.mdx_swift_plot(mark.text.str,mark.w,mark.h,unsafe{nil},0,0)
  if isnil(raw){return ''}
  defer {unsafe{C.free(raw)}}
  return unsafe{cstring_to_vstring(raw)}
 }
 return ''
}

fn (mut window DesktopWindow) click_chart(event ui.PointerEvent) {
 mut app:=window.current()
 parts:=event.action.split(':')
 if parts.len!=3 || app.mode!=.edit || app.blocks_loading {return}
 index:=parts[1].int()
 card:=app.cards[index] or {return}
 frame:=app.content_frame(ui.bounds())
 layout:=app.reader_display_layout(frame)
 x:=event.x-frame.x-reader_inset(frame.width)+app.horizontal_offset()
 y:=event.y-frame.y+ui.scroll_offset(ui.text_view_scroll_id(preview_id))
 z:=if app.paged {math.max(0.01,app.sheets.scale)} else {1.0}
 for item in layout.items {
  if item.kind!=.plugin || item.block!=index {continue}
  canvas:=component_canvas(card,item.frame.width/z,desktop_is_dark())
  plot:=canvas.plots[parts[2].int()] or {return}
  target:=plot.at((x-item.frame.x)/z,(y-item.frame.y)/z) or {return}
  window.binding_action('binding:jump:${index}:plot:${target}') or {ui.alert('MarkDocX',err.msg())}
  return
 }
}

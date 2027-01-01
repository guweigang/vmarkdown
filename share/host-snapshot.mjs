import {validSuggestions} from './suggestions.mjs'
import {validCharts} from './charts.mjs'
// Same block limits as server.js. Never interpret the host text as Markdown or HTML.
export async function hostSnapshot(bytes, picture) {
  const raw = bytes instanceof Uint8Array ? JSON.parse(new TextDecoder('utf-8', {fatal:true}).decode(bytes)) : bytes
  if (raw.version !== 1 || !Array.isArray(raw.blocks) || !raw.blocks.length ||
      raw.blocks.length > 3000 || !Number.isSafeInteger(raw.missing) || raw.missing < 0)
    throw Error('分享快照格式不兼容，请更新 MarkDocX。')
  const blocks = [], cache = new Map()
  let missing = raw.missing, size = 0
  for (const {kind, text = '', rows} of raw.blocks) {
    let block
    if (kind === 'table') {
      if (!Array.isArray(rows) || rows.length > 500 || !rows.every(row =>
        Array.isArray(row) && row.length <= 50 && row.every(s => typeof s === 'string' && s.length <= 5000)))
        throw Error('表格超出分享限制。')
      block = [kind, rows]
    } else if (kind === 'img') {
      if (!cache.has(text)) {
        const data = raw.assets?.[text]
        if (typeof data !== 'string') throw Error('快照图片不完整。')
        let jpeg
        try { jpeg = await picture(Uint8Array.from(atob(data), c => c.charCodeAt(0))) }
        catch { jpeg = null }
        if (jpeg && jpeg.length > 600000) throw Error('单张图片超过分享限制。')
        cache.set(text, jpeg)
      }
      const image = cache.get(text)
      if (!image) missing++
      block = image ? ['img', image] : ['p', '〔图片未包含〕']
    } else {
      if (!['h1','h2','h3','h4','h5','h6','p','blockquote','pre'].includes(kind) ||
          typeof text !== 'string' || text.length > 30000) throw Error('分享段落类型或长度超出限制。')
      block = [kind, text]
    }
    size += JSON.stringify(block).length
    if (size > 700000) throw Error('预览超过 700 KB，请减少图片后重试')
    blocks.push(block)
  }
  const title = (blocks.find(([kind]) => kind === 'h1')?.[1] || '当前文稿').slice(0,120)
  const doc={title,blocks}
  if(raw.charts && validCharts(raw.charts,blocks) && Object.keys(raw.charts).length) doc.charts=raw.charts
  if(raw.suggestions?.length){
    if(!validSuggestions(raw.suggestions,blocks))return {doc,missing,omittedSuggestions:true}
    doc.suggestions=raw.suggestions
  }
  return {doc,missing}
}

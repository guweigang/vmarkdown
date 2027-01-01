// Runs in the existing isolated VJSX plugin helper, once per group of fences.
const markdown = (() => {
  let registration
  const ui = Object.freeze({
    stack: (...children) => ({kind:'stack',children}),
    row: (...children) => ({kind:'row',children}),
    title: label => ({kind:'title',label}),
    text: label => ({kind:'text',label}),
    metric: (label,value,source) => ({kind:'metric',label,value:String(value),source}),
    chart({version=1,type,title,points,table,source,x,y,series,theme='ocean'}) {
      if(version===2) {
        if(!Array.isArray(series)||series.length!==2||!table||new Set([x,...series]).size!==3)
          throw Error('Expected a category and two distinct series')
      } else if (version!==1) throw Error('Expected ChartSpec v1')
      if (table) {
        const [header,...rows] = table.rows
        const columns = [x,...(version===2 ? series : [y])].map(name=>{
          const index=header.indexOf(name)
          if (!source || index<0 || header.lastIndexOf(name)!==index)
            throw Error('Expected unique columns')
          return index
        })
        // Keep a single row mask for all series. Compute addresses before
        // filtering so every point still opens the original spreadsheet cell.
        const [category,...fields]=columns
        const complete=[]
        rows.forEach((row,i)=>{
          const label=row[category]
          if (typeof label!=='string'||!label.trim()||Array.from(label).length>16||/[\x00-\x1f]/.test(label)) return
          if (fields.every(k=>/^\d{1,10}(?:\.\d{1,4})?$/.test(String(row[k])))) complete.push(i)
        })
        if (!complete.length) return ui.stack(ui.title(title),ui.text('等待完整数据 · Waiting for data'))
        if (complete.length>256) return ui.stack(ui.title(title),ui.text('请缩小数据范围 · Up to 256 categories'))
        points=fields.flatMap(k=>{
          let col='', n=k+1
          while(n){n--; col=String.fromCharCode(65+n%26)+col; n=Math.floor(n/26)}
          return complete.map(i=>({label:rows[i][category],value:rows[i][k],source:source+'.'+col+(i+2)}))
        })
        if (version===2) return {kind:'chart',value:type,label:title,points,series,theme}
      }
      return {kind:'chart',value:type,label:title,points}
    },
    bars: (label,points) => ({kind:'bars',label,points}),
    columns: (label,points) => ({kind:'columns',label,points})
  })
  function flatten(node, nodes, depth = 1) {
    if (depth > 4 || nodes.length >= 20) throw Error('Composition too large')
    const {kind,label,value,points,children} = node
    if (kind === 'stack' || kind === 'row') {
      if (!Array.isArray(children)) throw Error('Invalid layout')
      nodes.push({kind,count:children.length})
      for (const child of children) flatten(child,nodes,depth+1)
    } else {
      if (typeof label !== 'string' || !['text','title','metric','bars','columns','chart'].includes(kind))
        throw Error('Invalid component')
      if (kind === 'metric' && typeof value !== 'string') throw Error('Invalid metric')
      if (kind==='bars' || kind==='columns'||kind==='chart') {
        if (!Array.isArray(points) || points.length>(kind==='chart'?(node.series?512:256):6)) throw Error('Invalid series')
        const spec = kind==='chart' ? {value,...(node.series?{series:node.series,theme:node.theme}:{}),xs:points.some(p=>p.x!=null)?points.map(p=>String(p.x)):[]} : {}
        nodes.push({kind,label,...spec,sources:points.map(p=>p.source || ''),points:points.map(p=>{
          if(typeof p.label!=='string' || !['number','string'].includes(typeof p.value)) throw Error('Invalid point')
          return {label:p.label,value:String(p.value)}
        })})
      } else nodes.push(kind==='metric'?{kind,label,value,sources:[node.source || '']}:{kind,label})
    }
  }
  return Object.freeze({
    ui,
    registerBlock(name, hooks) {
      if (registration || typeof hooks?.parse !== 'function' || typeof hooks.render !== 'function')
        throw Error('Expected one synchronous block parser and renderer')
      registration = {name, hooks}
    },
    project(name, inputs) {
      if (name !== registration?.name) throw Error('Block registration mismatch')
      const {parse, render} = registration.hooks
      return inputs.map(input => {
        try {
          if (input == null) return {}
          const parsed = parse(Object.freeze(input))
          if (parsed == null || typeof parsed.then === 'function') return {}
          const view = render(parsed)
          if (!view || typeof view.then === 'function') return {}
          if (view.kind) {
            const nodes = []
            flatten(view,nodes)
            return {type:'composition',version:1,nodes}
          }
          const {type, tone, title, text} = view
          if (type !== 'callout' || typeof tone !== 'string' || typeof title !== 'string' ||
              typeof text !== 'string' || title.length > 128 || text.length > 640) return {}
          return {type, tone, title, text}
        } catch { return {} }
      })
    },
  })
})()
function run(name, inputs) { return {views: markdown.project(name, inputs)} }

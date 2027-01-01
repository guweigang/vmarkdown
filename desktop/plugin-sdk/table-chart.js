markdown.registerBlock('mdx-chart', {
  parse({content,bindings}) {
    const [ref,json,...rest]=content.trim().split(/\r?\n/)
    if(rest.length||!ref.startsWith('@table ')) throw Error('Expected chart binding')
    const source=ref.slice(7)
    const {x,series,kind:type,theme}=JSON.parse(json)
    return {version:2,source,table:bindings.tables[source],x,series,type,theme,
      title:series.join(' · ').slice(0,32)}
  },
  render(spec) {
    const header=spec.table.rows[0]
    const missing=[spec.x,...spec.series].filter(key=>header.indexOf(key)<0 || header.indexOf(key)!==header.lastIndexOf(key))
    if (missing.length) {
      return markdown.ui.stack(markdown.ui.title(spec.title),
        markdown.ui.text('请检查数据列 · Check columns · '+missing.join('、')))
    }
    return markdown.ui.chart(spec)
  }
})

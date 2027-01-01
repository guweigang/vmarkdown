// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.dashboard","name":"采购看板","blocks":["purchase-compare"]}
markdown.registerBlock('purchase-compare', {
  parse({content}) {
    const [title, ...lines] = content.trim().split('\n')
    if (!title || lines.length < 2 || lines.length > 6) throw Error('Expected 2–6 suppliers')
    const data = lines.map(line => {
      const parts = line.trim().split(/\s+/)
      if (parts.length !== 3 || !/^\d{1,8}(\.\d{1,2})?$/.test(parts[1]) || !/^\d{1,4}$/.test(parts[2]))
        throw Error('Expected supplier, quote, days')
      return {label:parts[0], quote:Number(parts[1]), days:Number(parts[2])}
    })
    return {title, data}
  },
  render({title, data}) {
    const {stack, row, title:heading, text, metric, bars, columns} = markdown.ui
    const min = Math.min(...data.map(d=>d.quote))
    const best = data.find(d=>d.quote===min)
    return stack(
      heading(title),
      row(metric('供应商', data.length+' 家'), metric('最低报价', min+' 元'), metric('最低价交期', best.days+' 天')),
      row(bars('含税报价（元）',data.map(d=>({label:d.label,value:d.quote}))),
          columns('交付周期（天）',data.map(d=>({label:d.label,value:d.days})))),
      text('最低报价来自'+best.label+'。下单前请确认交期。')
    )
  }
})

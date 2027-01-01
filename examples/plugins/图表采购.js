// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.charts","name":"图表采购","blocks":["purchase-charts"],"bindings":true}
markdown.registerBlock('purchase-charts', {
  parse({content, bindings}) {
    const [table, variable, title, priceType='column', dayType='line'] = content.trim().split(/\r?\n/)
    const {rows, formulas} = bindings.tables[table.slice(7)]
    const budget = bindings.vars[variable.slice(5)]
    const data = rows.slice(1).map(([label, qty, price, quote, days], i) => {
      if (!formulas['D'+(i+2)] || !/^\d+(\.\d+)?$/.test(quote) || !/^\d+$/.test(days))
        throw Error('Expected calculated quote and delivery days')
      const prefix = table.slice(7)+'.'
      return {label, amountCell:prefix+'D'+(i+2), dayCell:prefix+'E'+(i+2), quote:Number(quote), days:Number(days)}
    })
    if (!/^\d+(\.\d+)?$/.test(budget) || !data.length) throw Error('Check budget and quotes')
    return {title, data, source:table.slice(7), table:bindings.tables[table.slice(7)], priceType, dayType, budget:Number(budget)}
  },
  render({title, data, budget, source, table, priceType, dayType}) {
    const {stack, row, title:heading, text, metric, chart} = markdown.ui
    const min = Math.min(...data.map(d=>d.quote))
    const best = data.find(d=>d.quote===min)
    return stack(
      heading(title),
      row(metric('最低报价', min+' 元',best.amountCell), metric('预算余额', Math.round((budget-min)*100)/100+' 元',best.amountCell), metric('最低价交期', best.days+' 天',best.dayCell)),
      row(chart({type:priceType, title:'含税报价（元）', table, source, x:'供应商', y:'报价'}),
          chart({type:dayType, title:'交付周期（天）', table, source, x:'供应商', y:'交期'})),
      text('预算 '+budget+' 元 · '+best.label+' 报价最低')
    )
  }
})

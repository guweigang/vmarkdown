// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.bound","name":"联动采购","blocks":["purchase-live"],"bindings":true}
markdown.registerBlock('purchase-live', {
  parse({content, bindings}) {
    const [table, variable, title] = content.trim().split(/\r?\n/)
    const {rows, formulas} = bindings.tables[table.slice(7)]
    const budget = bindings.vars[variable.slice(5)]
    const data = rows.slice(1).map(([label, qty, price, quote, days], i) => {
      if (!formulas['D'+(i+2)] || !/^\d+(\.\d+)?$/.test(quote) || !/^\d+$/.test(days))
        throw Error('Expected calculated quote and delivery days')
      const prefix = table.slice(7)+'.'
      return {label, amountCell:prefix+'D'+(i+2), dayCell:prefix+'E'+(i+2), quote:Number(quote), days:Number(days)}
    })
    if (!/^\d+(\.\d+)?$/.test(budget) || !data.length) throw Error('Check budget and quotes')
    return {title, data, budget:Number(budget)}
  },
  render({title, data, budget}) {
    const {stack, row, title:heading, text, metric, bars, columns} = markdown.ui
    const min = Math.min(...data.map(d=>d.quote))
    const best = data.find(d=>d.quote===min)
    return stack(
      heading(title),
      row(metric('最低报价', min+' 元',best.amountCell), metric('预算余额', Math.round((budget-min)*100)/100+' 元',best.amountCell), metric('最低价交期', best.days+' 天',best.dayCell)),
      row(bars('含税报价（元）',data.map(d=>({label:d.label,value:d.quote,source:d.amountCell}))),
          columns('交付周期（天）',data.map(d=>({label:d.label,value:d.days,source:d.dayCell})))),
      text('预算 '+budget+' 元 · '+best.label+' 报价最低')
    )
  }
})

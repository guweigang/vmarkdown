// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.risk","name":"采购风险提示","blocks":["acme-risk"]}
markdown.registerBlock('acme-risk', {
  parse({content}) {
    const [level, title, ...body] = content.split('\n')
    if (!/^level: (high|medium|low)$/.test(level) || !title?.startsWith('title: '))
      throw Error('Expected level and title')
    return {level: level.slice(7), title: title.slice(7), text: body.join('\n')}
  },
  render({level, title, text}) {
    const tone = {high: 'danger', medium: 'warning', low: 'info'}[level]
    return {type: 'callout', tone, title, text}
  },
})

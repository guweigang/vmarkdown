// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.inventory","name":"文稿对象清单","commands":[{"id":"inventory","name":"统计文稿对象","reads":["document.objects"],"objectKinds":["heading","image","table","chart","formula","math","code_block","style"],"writes":[]}]}
function run(command, {objects}) {
  if (command !== 'inventory' || objects.version !== 1) throw Error('需要 MarkDocX C1')
  const names = {heading:'标题',image:'图片',table:'表格',chart:'图表',formula:'单元格公式',math:'数学公式',code_block:'代码块',style:'段落样式'}
  const summary = Object.entries(names).map(([kind, name]) => {
    const rows = objects.items.filter(item => item.kind === kind)
    return name + ' ' + rows.length + (rows.length ? '（首见第 ' + rows[0].line + ' 行）' : '')
  })
  return {message: summary.join('\n')}
}

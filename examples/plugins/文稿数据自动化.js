// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.data","name":"文稿数据自动化","commands":[{"id":"check","name":"检查连接变化","reads":["document.data"],"writes":[]},{"id":"compare","name":"比较另一份数据…","reads":["document.data"],"writes":[]},{"id":"refresh","name":"预览刷新","macro":true,"reads":["document.data"],"writes":[]},{"id":"change","name":"更换数据并预览…","macro":true,"reads":["document.data"],"writes":[]},{"id":"generate","name":"填报当前模板…","macro":true,"reads":["document.data"],"writes":[]}]}
function run(command, context) {
  return {snapshot: context.snapshot, dataRequest: command}
}
function main(ctx) {
  ctx.data.request(ctx.command)
}

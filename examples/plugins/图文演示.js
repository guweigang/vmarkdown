// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.briefing","name":"图文演示","commands":[{"id":"midnight","name":"深夜蓝放映","reads":["document.presentation"],"writes":[]},{"id":"paper","name":"白纸放映","reads":["document.presentation"],"writes":[]}]}
function run(theme, {snapshot, presentation: {kinds}}) {
  const slides = [0]
  let content = false, split = false
  for (const [i, kind] of kinds.entries()) {
    if (kind === 'hr') { split = true; continue }
    if (content && (split || kind === 'h1' || kind === 'h2')) slides.push(i)
    content = true
    split = false
  }
  const pages = slides.map((start, i) => {
    const blocks = kinds.slice(start, slides[i + 1] ?? kinds.length)
    const layout = i === 0 && blocks.includes('h1') ? 'cover'
      : blocks.includes('img') ? 'columns' : 'flow'
    const widgets = blocks.includes('table') ? ['cards', 'bars'] : []
    return {layout, widgets}
  })
  return {snapshot, slides, render: {version: 1, theme, pages}}
}

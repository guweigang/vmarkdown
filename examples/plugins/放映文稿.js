// markdocx-plugin: {"apiVersion":3,"id":"app.markdocx.example.slides","name":"幻灯片","commands":[{"id":"present","name":"放映文稿","reads":["document.presentation"],"writes":[]},{"id":"manual","name":"仅按分隔线放映","reads":["document.presentation"],"writes":[]}]}
function run(command, {snapshot, presentation}) {
  const slides = [0]
  const {kinds} = presentation
  let split = false, content = false
  for (const [i, kind] of kinds.entries()) {
    if (kind === 'hr') { split = true; continue }
    if (content && (split || (command !== 'manual' && (kind === 'h1' || kind === 'h2')))) slides.push(i)
    split = false
    content = true
  }
  return {snapshot, slides}
}

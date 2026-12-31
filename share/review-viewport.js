// Rebuild from verified UTF-16 coordinates after polling splits text into marks.
function quotedRange(field, target) {
  if (
    !field ||
    field.textContent.slice(target.start, target.end) !== target.quote
  )
    return
  const nodes = document.createTreeWalker(field, NodeFilter.SHOW_TEXT)
  const range = document.createRange()
  let pos = 0,
    text
  while ((text = nodes.nextNode())) {
    const end = pos + text.length
    if (target.start >= pos && target.start < end)
      range.setStart(text, target.start - pos)
    if (target.end <= end) {
      range.setEnd(text, target.end - pos)
      return range
    }
    pos = end
  }
}

export function reviewViewport(panel, paper, draft, getTarget, fieldFor) {
  const mobile = matchMedia('(max-width:900px)')
  const vv = window.visualViewport
  const root = paper.parentElement
  let frame = 0,
    follow = false
  const highlight = 'mdx-quote'
  function place() {
    frame = 0
    const height = vv?.height ?? innerHeight
    const top = vv?.offsetTop ?? 0
    const gap = Math.max(0, innerHeight - height - top)
    const active = !panel.hidden && getTarget()
    const field = active && fieldFor(active)
    const range = field && quotedRange(field, active)
    if (window.CSS?.highlights && window.Highlight) {
      if (range) CSS.highlights.set(highlight, new Highlight(range))
      else CSS.highlights.delete(highlight)
    }
    root.style.setProperty('--visible-height', height + 'px')
    root.style.setProperty('--keyboard-gap', gap + 'px')
    panel.classList.toggle('compact', height < 560)
    panel.classList.toggle('tiny', height < 310)
    if (!range || !mobile.matches || !follow) return
    follow = false
    // Horizontal scrolling must stay inside the table.
    const wide = field.closest('.wide')
    if (wide) {
      const box = wide.getBoundingClientRect(),
        rect = range.getBoundingClientRect()
      if (rect.left < box.left || rect.right > box.right)
        wide.scrollLeft += rect.left + rect.width / 2 - box.left - box.width / 2
    }
    const ceiling =
      Math.max(
        top,
        paper
          .closest('.layout')
          .parentElement.querySelector('header')
          ?.getBoundingClientRect().bottom ?? 0,
      ) + 8
    const floor = panel.getBoundingClientRect().top - 8
    const rect = range.getBoundingClientRect()
    if (floor > ceiling) {
      const extra = Math.max(0, (floor - ceiling - rect.height) / 2)
      const delta = rect.top - ceiling - extra
      if (Math.abs(delta) > 1) window.scrollBy(0, delta)
    }
  }
  function schedule(center = false) {
    follow ||= center
    if (!frame) frame = requestAnimationFrame(place)
  }
  const resize = () => schedule(true)
  const pan = () => schedule(document.activeElement === draft)
  const observer = new ResizeObserver(resize)
  observer.observe(panel)
  observer.observe(paper)
  vv?.addEventListener('resize', resize)
  vv?.addEventListener('scroll', pan)
  window.addEventListener('resize', resize)
  draft.addEventListener('focus', resize)
  return {
    schedule,
    reveal() {
      cancelAnimationFrame(frame)
      follow = true
      place()
    },
    destroy() {
      cancelAnimationFrame(frame)
      observer.disconnect()
      vv?.removeEventListener('resize', resize)
      vv?.removeEventListener('scroll', pan)
      window.removeEventListener('resize', resize)
      draft.removeEventListener('focus', resize)
      window.CSS?.highlights?.delete(highlight)
    },
  }
}

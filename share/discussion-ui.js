import { reviewViewport } from './review-viewport.js'
export function discussionUI({
  paper,
  tools,
  suggestions = [],
  btn,
  node,
  random,
  passkey,
  loginLabel,
  call,
}) {
  const icon = tools.querySelector('.review button')
  icon.parentElement.classList.add('enabled')
  icon.title = '在线审阅'
  const panel = node('div', paper.parentElement, null, 'discussion')
  panel.hidden = true
  const bar = node('div', panel, null, 'discussionBar')
  const heading = node('b', bar, '在线审阅')
  const filters = node('div', panel, null, 'reviewFilters')
  filters.hidden = true
  filters.setAttribute('role', 'group')
  filters.setAttribute('aria-label', '讨论状态')
  let filter = 0
  const list = node('div', panel, null, 'threads')
  const matches = (t, i) => i === 0 || (i === 2) === !!t.resolved
  function filterBy(i) {
    filter = i
    for (const [index, b] of Array.from(filters.children).entries())
      b.setAttribute('aria-pressed', String(index === i))
    for (const [index, el] of Array.from(
      list.querySelectorAll('.thread'),
    ).entries())
      el.hidden = !matches(threads[index], i)
    const empty = list.querySelector('.empty-filter')
    if (empty) empty.hidden = threads.some((t) => matches(t, i))
  }
  for (const [i, label] of ['全部', '待处理', '已解决'].entries())
    btn(filters, label, () => {
      filterBy(i)
      list.scrollTop = 0
    })

  const footer = node('div', panel, null, 'composer')
  const info = node('div', footer)
  const draft = node('textarea', footer)
  draft.placeholder = '输入批注…'
  draft.maxLength = 1500
  const actions = node('div', footer, null, 'row')
  const status = node('small', panel)
  status.setAttribute('role', 'status')
  let owner = false,
    threads = [],
    selected,
    anchor,
    pending,
    me = '',
    suspended = null,
    serial = 0,
    closed = false,
    dirty = false
  const fields = new Map(
    [...paper.querySelectorAll('[data-field]')].map((el) => [
      el.dataset.field,
      el,
    ]),
  )
  const key = (t) => [t.block, t.row, t.col].join(',')
  let current = null
  panel.setAttribute('role', 'region')
  panel.setAttribute('aria-label', '在线审阅')
  draft.setAttribute('aria-label', '审阅意见')
  const viewport = reviewViewport(
    panel,
    paper,
    draft,
    () => (footer.hidden ? current : anchor || selected),
    (t) => fields.get(key(t)),
  )
  function show(open) {
    if (!open) draft.blur()
    panel.hidden = !open
    viewport.schedule(open)
    icon.setAttribute('aria-expanded', String(open))
    if (open) float.hidden = true
  }
  function compose(a, t) {
    if (draft.disabled) return
    if (draft.value.trim() && !confirm('放弃尚未发送的内容？')) return
    actions.firstChild.disabled = false
    draft.value = ''
    pending = null
    anchor = a
    selected = t
    info.textContent = a ? '批注 · ' + a.quote : t ? '回复 · ' + t.quote : ''
    footer.hidden = !me || (!a && !t)
    draft.placeholder = t ? '输入回复…' : '输入批注…'
    show(true)
    if (t) focus(t.id, true)
    if (me && !footer.hidden) draft.focus({ preventScroll: true })
    else draft.blur()
    viewport.schedule(true)
  }
  footer.hidden = true
  function focus(id, fromPaper) {
    current = threads.find((t) => t.id === id)
    if (current && !matches(current, filter)) filterBy(0)
    show(true)
    for (const el of panel.querySelectorAll('.thread'))
      el.classList.toggle('active', el.dataset.id === id)
    let first
    for (const el of paper.querySelectorAll('mark')) {
      const hit = el.ids.includes(id)
      el.classList.toggle('active', hit)
      if (hit && !first) first = el
    }
    const card = list.querySelector('[data-id="' + id + '"]')
    if (card) list.scrollTop = card.offsetTop - 10
    if (fromPaper) viewport.reveal()
    if (!fromPaper && first) {
      if (matchMedia('(max-width:900px)').matches) show(false)
      first.scrollIntoView({ block: 'center', inline: 'nearest' })
    }
  }
  function paint() {
    if (threads.length && !window.getSelection().isCollapsed) {
      dirty = true
      return
    }
    dirty = false
    viewport.schedule()
    for (const [name, el] of fields) {
      const items = threads.filter((t) => key(t) === name)
      if (!items.length && !el.querySelector('mark')) continue
      const text = el.textContent
      const cuts = [
        ...new Set([0, text.length, ...items.flatMap((t) => [t.start, t.end])]),
      ].sort((a, b) => a - b)
      el.replaceChildren()
      for (let i = 1; i < cuts.length; i++) {
        const a = cuts[i - 1],
          b = cuts[i],
          str = text.slice(a, b)
        const ids = items
          .filter((t) => t.start <= a && t.end >= b)
          .map((t) => t.id)
        if (!ids.length) {
          el.append(str)
          continue
        }
        const mark = node('mark', el, str)
        mark.classList.toggle('active', ids.includes(current?.id))
        mark.ids = ids
        mark.tabIndex = 0
        mark.role = 'button'
        let cycle = 0
        mark.onclick = () => {
          if (getSelection().isCollapsed) focus(ids[cycle++ % ids.length], true)
        }
        mark.onkeydown = (e) => {
          if (e.key === 'Enter') mark.click()
        }
      }
    }
  }
  function draw() {
    if (current) current = threads.find((t) => t.id === current.id)
    const top = list.scrollTop
    list.replaceChildren()
    heading.textContent = '在线审阅 · ' + threads.length
    if (!me) {
      node('p', list, '使用 MarkDocX 账号查看讨论或添加批注。')
      for (const [label, kind] of [
        [loginLabel, 'login'],
        ['创建账号', 'register'],
      ])
        btn(list, label, async () => {
          try {
            await passkey(kind)
            await refresh()
          } catch (e) {
            status.classList.add('problem')
            status.textContent = e.message
          }
        })
    } else if (!threads.length)
      node('p', list, '选中一段文字或单元格内的文字，添加第一条批注。')
    for (const t of threads) {
      const card = node('div', list, null, 'thread')
      card.dataset.id = t.id
      card.classList.toggle('active', current?.id === t.id)
      if(t.ai){
        card.classList.add('ai-change')
        const title=node('div',card,null,'ai-head')
        node('b',title,'AI 建议 · '+t.label)
        btn(title,'定位',()=>focus(t.id,false),'respond').title='定位原文'
        node('div',card,'−  '+t.quote,'ai-before')
        node('div',card,'+  '+t.replacement,'ai-after')
        const split=t.ballots.some(v=>v.approve)&&t.ballots.some(v=>!v.approve)
        if(split)node('strong',card,'意见分歧 · 由作者决定','ai-split')
        if(t.ballots.length)node('div',card,t.ballots.map(v=>(v.mine?'我':v.author)+' '+(v.approve?'赞成':'反对')).join(' · '),'ai-summary')
        if(!t.resolved){
          const buttons=node('div',card,null,'ai-actions')
          let busy=false
          for(const approve of [true,false])btn(buttons,approve?'赞成':'反对',async()=>{
            if(busy||!me)return
            busy=true
            try{
              await call('vote',{key:t.key,approve,expected:me})
              await refresh()
            }catch(e){
              if(e.status===409)await refresh()
              status.classList.add('problem')
              status.textContent=e.status===409?'已有意见或建议已变化，请核对。':e.message
            }finally{busy=false}
          },approve?'primary':'respond')
        }
        continue
      }
      btn(card, t.quote, () => focus(t.id, false), 'excerpt').title = '定位原文'
      for (const m of [t, ...t.replies]) {
        node(
          'small',
          card,
          (m.author === me ? '我' : '审阅人 ' + m.author) +
            ' · ' +
            new Date(m.created * 1000).toLocaleString('zh-CN', {
              month: 'numeric',
              day: 'numeric',
              hour: '2-digit',
              minute: '2-digit',
            }),
        )
        node('div', card, m.text, 'body')
      }
      if (t.resolved) node('small', card, '已解决 · ' + t.resolved)
      else btn(card, '回复', () => compose(null, t), 'respond')
      if (owner)
        btn(
          card,
          t.resolved ? '重新打开' : '解决讨论',
          async () => {
            try {
              await call('resolve', {
                parent: t.id,
                version: t.version,
                count: t.replies.length,
                closed: !t.resolved,
                expected: me,
              })
              await refresh()
            } catch (e) {
              await refresh()
              status.textContent =
                e.status === 409 ? '讨论有新变化，请核对后再操作' : e.message
            }
          },
          'respond',
        )
    }
    filters.hidden = !me || !threads.length
    if (threads.length) node('p', list, '没有符合条件的讨论', 'empty-filter')
    filterBy(filter)
    list.scrollTop = top
    footer.hidden = !me || (!selected && !anchor)
    const locked =
      selected && threads.find((t) => t.id === selected.id)?.resolved
    actions.firstChild.disabled = !!locked
    if (selected)
      info.textContent =
        (locked ? '已解决，草稿已保留 · ' : '回复 · ') + selected.quote
    paint()
  }
  async function refresh() {
    const seq = ++serial
    try {
      const data = await call('threads')
      if(Array.isArray(data.votes))data.threads=[
        ...suggestions.map(s=>{
          const ballots=data.votes.filter(v=>v.key===s.key)
          return {...s,id:'ai-'+s.key,ai:true,start:0,end:s.quote.length,ballots,resolved:ballots.some(v=>v.mine)?'voted':''}
        }),
        ...data.threads
      ]
      if (closed || seq !== serial) return
      if (
        !me ||
        me !== data.account ||
        JSON.stringify(threads) !== JSON.stringify(data.threads)
      ) {
        if (me && me !== data.account) {
          draft.value = ''
          anchor = selected = null
        }
        if(suspended){
          if(suspended.me===data.account){
            draft.value=suspended.text
            anchor=suspended.anchor
            selected=suspended.selected
            pending=suspended.pending
          }
          suspended=null
        }
        owner = data.owner
        me = data.account
        threads = data.threads
        draw()
      }
      status.textContent = suggestions.length?'每项可表态一次，正文由作者确认后修改。':'讨论对所有获准的登录用户可见'
      status.classList.remove('problem')
    } catch (e) {
      if (closed || seq !== serial) return
      if ([401, 403, 410].includes(e.status)) {
        if(e.status!==403)suspended=null
        if (me) {
          if(e.status===403 && (selected||anchor))suspended={me,text:draft.value,anchor,selected,pending}
          anchor = selected = pending = null
        }
        me = ''
        threads = []
        draft.value = ''
        draw()
      }
      status.classList.add('problem')
      status.textContent = e.status === 403 ? '请登录参与审阅' : e.message
    }
  }
  btn(bar, '刷新', refresh)
  btn(bar, '关闭', () => show(false))
  icon.onclick = () => {
    show(panel.hidden)
    if (!panel.hidden) refresh()
  }
  btn(
    actions,
    '发送',
    async () => {
      const text = draft.value.trim()
      if (!text || (!anchor && !selected)) return
      const request = pending?.text === text ? pending.request : random()
      pending = { text, request }
      draft.disabled = true
      try {
        const parent = selected?.id
        const result = await call('post', {
          text,
          request,
          parent,
          anchor,
          expected: me,
        })
        suspended = null
        draft.value = ''
        pending = anchor = selected = null
        footer.hidden = true
        await refresh()
        if (!closed) focus(parent || result.id, true)
      } catch (e) {
        status.classList.add('problem')
        status.textContent = e.message
      } finally {
        draft.disabled = false
      }
    },
    'primary',
  )
  btn(actions, '取消', () => {
    if (!draft.disabled) {
      draft.value = ''
      compose()
    }
  })
  const float = btn(
    document.body,
    '添加批注',
    () => {
      const a = float.anchor
      if (!a || draft.disabled) return
      getSelection().removeAllRanges()
      compose(a)
      refresh()
    },
    'primary annotate',
  )
  float.hidden = true
  float.onpointerdown = (e) => e.preventDefault()
  let touch
  float.addEventListener(
    'touchstart',
    (e) => {
      touch = e.touches.length === 1 ? e.touches[0] : null
      if (touch) e.preventDefault()
    },
    { passive: false },
  )
  float.addEventListener(
    'touchend',
    (e) => {
      const end = e.changedTouches[0]
      if (
        touch &&
        !e.touches.length &&
        Math.hypot(end.clientX - touch.clientX, end.clientY - touch.clientY) <
          12
      ) {
        e.preventDefault()
        float.click()
      }
      touch = null
    },
    { passive: false },
  )
  function selection() {
    float.hidden = true
    const s = getSelection()
    if (!s.rangeCount || s.isCollapsed) {
      if (dirty) paint()
      return
    }
    const r = s.getRangeAt(0)
    const field = (n) =>
      (n.nodeType === 3 ? n.parentElement : n)?.closest('[data-field]')
    const el = field(r.startContainer)
    if (!el || el !== field(r.endContainer) || !paper.contains(el)) return
    const quote = r.toString()
    if (!quote.trim() || quote.length > 500) return
    const prefix = document.createRange()
    prefix.selectNodeContents(el)
    prefix.setEnd(r.startContainer, r.startOffset)
    const start = prefix.toString().length
    const [block, row, col] = el.dataset.field.split(',').map(Number)
    float.anchor = { block, row, col, start, end: start + quote.length, quote }
    const rect = r.getBoundingClientRect()
    const vv = window.visualViewport
    const top = Math.max(56, vv?.offsetTop || 0)
    const bottom = Math.min(
      (vv?.height || innerHeight) + (vv?.offsetTop || 0),
      !panel.hidden && innerWidth <= 900
        ? panel.getBoundingClientRect().top
        : Infinity,
    )
    if (rect.bottom < top || rect.top > bottom) return
    float.hidden = false
    float.style.left =
      Math.max(
        6,
        Math.min(
          innerWidth - float.offsetWidth - 6,
          rect.left + rect.width / 2 - float.offsetWidth / 2,
        ),
      ) + 'px'
    const space = float.offsetHeight + 14
    const y = rect.bottom + space < bottom ? rect.bottom + 10 : rect.top - space
    float.style.top = Math.max(top + 4, Math.min(bottom - space, y)) + 'px'
  }
  document.addEventListener('selectionchange', selection)
  window.addEventListener('scroll', selection, true)
  refresh()
  const syncSession = () => { if (!document.hidden) refresh() }
  window.addEventListener('mdx-session', syncSession)
  document.addEventListener('visibilitychange', syncSession)
  const timer = setInterval(() => {
    if (!document.hidden && me) refresh()
  }, 15000)
  return () => {
    viewport.destroy()
    panel.remove()
    closed = true
    clearInterval(timer)
    window.removeEventListener('mdx-session', syncSession)
    document.removeEventListener('visibilitychange', syncSession)
    float.remove()
    document.removeEventListener('selectionchange', selection)
    window.removeEventListener('scroll', selection, true)
  }
}

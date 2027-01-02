import {Dashboard} from './chart'
import {adjacentChart, validCharts} from '../charts.mjs'
import {phoneDevice} from './scan'
import { ReaderAccount } from './reader-account'
import { Appearance } from './appearance'
import { Loading } from './common'
import React, { useState, useEffect, useRef } from 'react'
import {
  Undo2, Redo2, RotateCcw, ChartColumn, FileDown, Home,
  PanelLeft,
  PlusSquare,
  Table,
  TextCursorInput,
  Image,
  MessageSquareText,
  Share,
  Paintbrush,
  FileText,
  Link,
  Printer,
  LockKeyhole,
  RefreshCw,
  X,
  Send,
  Reply,
  MessageSquarePlus,
} from 'lucide-react'
import { Button, buttonVariants } from './ui/button'
import { badgeVariants } from './ui/badge'
import { textareaClasses } from './ui/textarea'
import { Input } from './ui/input'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuTrigger,
  DropdownMenuItem,
  DropdownMenuLabel,
} from './ui/dropdown-menu'
import { api, passkey, id, link, random, date, Gate } from './common'
import { discussionUI } from '../discussion-ui'

export const Paper = React.memo(function Paper({ doc, expires, review }) {
  const charts = validCharts(doc.charts,doc.blocks) ? doc.charts : {}
  return (
    <article>
      {doc.blocks.map(([type, text], i) => {
        if (type === 'pre') {
          const nodes = adjacentChart(doc.blocks, i)
          if (nodes) return <React.Fragment key={i}>
            <Dashboard nodes={nodes}/>
            <details><summary className="hint">图表配置</summary>
              <pre data-field={[i,-1,-1].join(',')}>{text}</pre>
            </details>
          </React.Fragment>
        }
        if (type === 'table')
          return (
            <div className="wide" key={i}>
              <table>
                <tbody>
                  {text.map((row, r) => (
                    <tr key={r}>
                      {row.map((cell, c) => {
                        const Cell = r ? 'td' : 'th'
                        return (
                          <Cell
                            className={/^[￥¥\d.,]+$/.test(cell) ? 'num' : ''}
                            data-field={[i, r, c].join(',')}
                            key={c}
                          >
                            {cell}
                          </Cell>
                        )
                      })}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )
        if (type === 'img' && charts[i]) return <Dashboard key={i} nodes={charts[i]}/>
        if (type === 'img') return <img alt="" key={i} src={text} />
        if (!['p', 'pre', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote'].includes(type))
          return null
        const tone = type === 'blockquote' && text.includes('\n')
          ? { '‼ ': 'danger', '⚠ ': 'warning', 'ⓘ ': 'info' }[text.slice(0, 2)]
          : undefined
        return React.createElement(
          type,
          { key: i, 'data-tone': tone, 'data-field': [i, -1, -1].join(',') },
          text,
        )
      })}
      {expires && (
        <footer>
          MarkDocX {review ? '可批注' : '只读'}快照 · 有效至 {date(expires)}
        </footer>
      )}
    </article>
  )
})
function Tool({ label, icon: Icon, children, ...props }) {
  const b = (
    <Button
      variant="ghost"
      size="icon"
      aria-label={label}
      title={label}
      {...props}
    >
      <Icon />
    </Button>
  )
  return children ? (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>{b}</DropdownMenuTrigger>
      <DropdownMenuContent align="end">{children}</DropdownMenuContent>
    </DropdownMenu>
  ) : (
    b
  )
}
function Restricted({ label, icon }) {
  return (
    <Tool label={label} icon={icon}>
      <DropdownMenuLabel>只读快照</DropdownMenuLabel>
      <p className="p-2 text-sm text-muted-foreground">请在原稿中{label}。</p>
    </Tool>
  )
}
// Keep native DOM Range boundaries stable while menus, zoom and outline change.
function useDiscussion(ref, code, review, suggestions) {
  useEffect(() => {
    if (!review) return
    const paper = ref.current.querySelector('article'),
      tools = ref.current.querySelector('header')
    const node = (tag, parent, text, cls = '') => {
      const el = document.createElement(tag)
      el.className = tag === 'textarea' ? textareaClasses : cls
      if (tag === 'small' && text?.startsWith('已解决'))
        el.className = badgeVariants({
          variant: 'secondary',
          className: 'resolved',
        })
      if (
        tag === 'small' &&
        parent.classList.contains('thread') &&
        !el.className
      ) {
        const [author, time] = text.split(' · ')
        el.className = 'byline'
        const avatar = node(
          'span',
          el,
          author === '我'
            ? '我'
            : author.replace('审阅人 ', '').slice(0, 2).toUpperCase(),
          'avatar',
        )
        avatar.setAttribute('aria-hidden', 'true')
        node('b', el, author)
        node('span', el, time)
      } else if (text != null) el.textContent = text
      parent.append(el)
      return el
    }
    const btn = (p, text, run, cls = '') => {
      const b = node(
        'button',
        p,
        text,
        buttonVariants({
          variant: cls.includes('primary') ? 'default' : 'ghost',
          size: 'sm',
          className: cls,
        }),
      )
      const Icon =
        cls === 'excerpt'
          ? null
          : ref.current.querySelector('[data-action-icon="' + text + '"] svg')
      if (Icon) {
        const el = document.createElement('span')
        el.className = 'action-icon'
        b.prepend(el)
        el.append(Icon.cloneNode(true))
        if (p.classList.contains('discussionBar')) {
          b.title = text
          b.classList.add('mini')
        }
      }
      b.onclick = async () => {
        if (b.disabled) return
        b.disabled = true
        try {
          await run()
        } finally {
          b.disabled = false
        }
      }
      return b
    }
    return discussionUI({
      suggestions,
      paper,
      tools,
      node,
      btn,
      random,
      loginLabel:phoneDevice?'使用通行密钥登录':'扫码登录',
      passkey: async kind=>{
        if(kind==='login'&&!phoneDevice){
          window.dispatchEvent(new Event('mdx-login'))
          return
        }
        if(kind==='register'){
          window.open('/read?register','_blank','noopener,noreferrer')
          throw Error('完成注册后请刷新本页，原文链接仍保留在此。')
        }
        await passkey(kind)
        window.dispatchEvent(new Event('mdx-session'))
      },
      call: (op, args) => api(op, { id, code, ...args }),
    })
  }, [code, review, suggestions])
}
// Keep the original block indexes for text anchors, even with duplicate headings.
function Outline({ blocks, jump }) {
  const roots = []
  const parents = []
  blocks.forEach(([type, title], index) => {
    if (!/^h[1-6]$/.test(type)) return
    const level = Number(type[1])
    while (parents.length && parents[parents.length - 1].level >= level)
      parents.pop()
    const item = { index, level, title, children: [] }
    const siblings = parents.length ? parents[parents.length - 1].children : roots
    siblings.push(item)
    parents.push(item)
  })
  function list(items) {
    return (
      <ul>
        {items.map(({ index, title, children }) => (
          <li key={index}>
            <Button
              variant="ghost"
              className="h-auto w-full justify-start whitespace-normal px-2 py-1.5 text-left focus-visible:ring-inset"
              onClick={() => jump(index)}
            >
              <span className="min-w-0 [overflow-wrap:anywhere]">{title}</span>
            </Button>
            {children.length > 0 && list(children)}
          </li>
        ))}
      </ul>
    )
  }
  return (
    <nav aria-label="文稿目录" className="doc-outline">
      {roots.length ? list(roots) : <p className="px-2 text-sm">暂无标题</p>}
    </nav>
  )
}

export function Reader({ doc, expires, review, code, editor, children }) {
  const ref = useRef(),
    [outline, toggle] = useState(false),
    [note, say] = useState('')
  useDiscussion(ref, code, review, doc.suggestions)
  function style(key, value) {
    ref.current.querySelector('article').style.setProperty(key, value)
  }
  function jump(i) {
    if (innerWidth <= 800) { toggle(false); editor?.close() }
    ref.current.querySelector('[data-field="' + i + ',-1,-1"]').scrollIntoView()
  }
  return (
    <div ref={ref}>
      <div hidden aria-hidden="true">
        {Object.entries({
          刷新: RefreshCw,
          关闭: X,
          发送: Send,
          回复: Reply,
          添加批注: MessageSquarePlus,
        }).map(([action, Icon]) => (
          <span key={action} data-action-icon={action}>
            <Icon />
          </span>
        ))}
      </div>
      <header className="reader">
        <Tool
          id="toc"
          label="目录"
          icon={PanelLeft}
          aria-expanded={outline}
          onClick={() => { if(innerWidth<=800)editor?.close();toggle(!outline) }}
        />
        <b className="min-w-0 flex-1 truncate text-sm">{doc.title}</b>
        {editor ? <>
          <div className="pill edit">
            <Tool label={editor.t('撤销','Undo')} icon={Undo2} disabled={!editor.canUndo} onClick={editor.undo}/>
            <Tool label={editor.t('重做','Redo')} icon={Redo2} disabled={!editor.canRedo} onClick={editor.redo}/>
          </div>
          <div className="pill edit">
            <Tool label={editor.t('定位报价表','Go to table')} icon={Table} onClick={editor.table}/>
            <Tool label={editor.t('定位图表','Go to chart')} icon={ChartColumn} onClick={editor.chart}/>
          </div>
          <div className="pill review enabled" data-ai={editor.count||undefined}>
            <Tool label={editor.t('修订','Review')} className="reviewtoggle" icon={MessageSquareText} aria-expanded={editor.visible} onClick={()=>{toggle(false);editor.review()}}/>
          </div>
        </> : <>
        <div className="pill edit">
          <Restricted label="插入" icon={PlusSquare} />
        </div>
        <div className="pill edit">
          <Restricted label="插入表格" icon={Table} />
          <Restricted label="插入文本" icon={TextCursorInput} />
          <Restricted label="插入图片" icon={Image} />
        </div>
        <div className={'pill review' + (review ? ' enabled' : '')} data-ai={review && doc.suggestions?.length || undefined}>
          {review ? (
            <Tool label="审阅" icon={MessageSquareText} />
          ) : (
            <Restricted label="审阅" icon={MessageSquareText} />
          )}
        </div>
        </>}
        <select
          aria-label="缩放"
          defaultValue="100"
          onChange={(e) => style('--scale', +e.target.value / 100)}
        >
          {[75, 90, 100, 110, 125, 150, 175, 200].map((n) => (
            <option key={n} value={n}>
              {n}%
            </option>
          ))}
        </select>
        <div className="pill">
          <Tool label="分享" icon={Share}>
            {editor && <>
              <DropdownMenuItem onSelect={editor.download} disabled={editor.invalid}><FileDown/>{editor.t('下载正文和表格 · Markdown','Download text and table · Markdown')}</DropdownMenuItem>
              <DropdownMenuItem onSelect={editor.reset}><RotateCcw/>{editor.t('重置示例','Reset sample')}</DropdownMenuItem>
              <DropdownMenuItem onSelect={()=>location.assign('https://markdocx.app/')}><Home/>{editor.t('返回官网','Home')}</DropdownMenuItem>
            </>}
            <DropdownMenuItem
              onSelect={async () => {
                try {
                  await navigator.clipboard.writeText(editor?location.href:link(id))
                  say('链接已复制')
                  setTimeout(() => say(''), 1800)
                } catch {
                  say('请复制浏览器地址栏中的链接')
                }
              }}
            >
              <Link />
              {editor?editor.t("复制空白示例链接（不含修改）","Copy sample link without edits"):"复制链接"}
            </DropdownMenuItem>
            <DropdownMenuItem onSelect={() => window.print()}>
              <Printer />
              打印…
            </DropdownMenuItem>
          </Tool>
        </div>
        <div className="pill">
          <Appearance />
        </div>
        <div className="pill pair">
          <Tool label="阅读格式" icon={Paintbrush}>
            <DropdownMenuLabel>阅读行距</DropdownMenuLabel>
            {[
              ['紧凑', 1.55],
              ['标准', 1.95],
              ['宽松', 2.3],
            ].map(([name, n]) => (
              <DropdownMenuItem
                key={name}
                onSelect={() => style('line-height', n)}
              >
                {name}
              </DropdownMenuItem>
            ))}
          </Tool>
          <Tool label="文稿信息" icon={FileText}>
            <DropdownMenuLabel className="max-w-64 break-all">
              {doc.title}
            </DropdownMenuLabel>
            <div className="p-2 text-sm">
              {editor ? "Playground · 仅本页修改" : <>{review ? '可批注' : '只读'}快照 · 有效至 {date(expires)}</>}
            </div>
          </Tool>
        </div>
        <ReaderAccount />
      </header>
      {note && (
        <div
          role="status"
          className="fixed top-16 right-4 z-10 rounded-md border bg-card p-3 shadow"
        >
          {note}
        </div>
      )}
      {editor?.toolbar}
      <main className="layout">
        <aside hidden={!outline}>
          <b>文稿目录</b>
          {outline && <Outline blocks={doc.blocks} jump={jump} />}
        </aside>
        {editor ? children : <Paper {...{ doc, expires, review }} />}
      </main>
    </div>
  )
}
export function Shared() {
  const [result, set] = useState(),
    [error, fail] = useState(),
    [busy, wait] = useState(true)
  const current = useRef(0),
    timer = useRef()
  async function read(code = '', check = false, review) {
    clearTimeout(timer.current)
    const seq = ++current.current
    if (!check) wait(true)
    try {
      const data = await api(check ? 'check' : 'read', { id, code }).catch(async (e) => {
        if (check || !([502, 503, 504].includes(e.status) ||
            e instanceof TypeError || e.name === 'TimeoutError')) throw e
        await new Promise(resolve => setTimeout(resolve, 500))
        if (seq !== current.current) throw e
        return api('read', { id, code })
      })
      if (seq !== current.current) return
      if (check && data.review !== review) return read(code)
      if (!check) {
        set({ ...data, code })
        fail(null)
      }
      timer.current = setTimeout(() => read(code, true, data.review), 20000)
    } catch (e) {
      if (seq === current.current) {
        set(null)
        fail({ ...e, wrong: !!code })
      }
    } finally {
      if (seq === current.current) wait(false)
    }
  }
  useEffect(() => {
    read()
    const restore = (e) => {
      if (e.persisted) location.reload()
    }
    window.addEventListener('pageshow', restore)
    return () => {
      ++current.current
      clearTimeout(timer.current)
      window.removeEventListener('pageshow', restore)
    }
  }, [])
  useEffect(() => {
    function check() {
      if (!document.hidden && result) read(result.code, true, result.review)
    }
    document.addEventListener('visibilitychange', check)
    return () => document.removeEventListener('visibilitychange', check)
  }, [result])
  if (result) return <Reader key={String(result.review)} {...result} />
  if (error?.status === 401)
    return (
      <Gate
        title="需要访问码"
        description="此文稿受保护，请输入分享者单独发送的访问码。"
      >
        <form
          className="grid gap-4"
          onSubmit={(e) => {
            e.preventDefault()
            read(e.currentTarget.elements.code.value.trim())
          }}
        >
          <Input
            name="code"
            autoFocus
            type="password"
            placeholder="粘贴访问码"
            required
          />
          {error.wrong && <p role="alert">访问码不正确或已更新</p>}
          <Button disabled={busy}>
            <LockKeyhole />
            打开文稿
          </Button>
        </form>
      </Gate>
    )
  if (error)
    return error.status === 410 ? (
      <Gate
        title="此分享已失效"
        description="链接已被撤销或已过期，请联系分享者。"
      />
    ) : (
      <Gate title="暂时无法打开" description="请检查网络连接后重试。">
        <Button onClick={() => read()}>重试</Button>
      </Gate>
    )
  return <Loading>正在打开文稿…</Loading>
}

import React, { useRef, useState, useEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { EditorState, Compartment } from '@codemirror/state'
import { EditorView, keymap } from '@codemirror/view'
import {
  history,
  historyKeymap,
  defaultKeymap,
  undo,
  redo,
  undoDepth,
  redoDepth,
  isolateHistory,
} from '@codemirror/commands'
import {
  PanelLeft,
  Undo2,
  Redo2,
  Bold,
  Italic,
  Strikethrough,
  Code,
  Download,
  ChevronDown,
  Ellipsis,
  Heading2,
  RotateCcw,
  Check,
  Pencil,
  Eye,
  FileCode2,
  Table,
} from 'lucide-react'
import { Button } from '../web/ui/button'
import { Appearance } from '../web/appearance'
import {
  DropdownMenu as Menu,
  DropdownMenuTrigger as Trigger,
  DropdownMenuContent as Items,
  DropdownMenuItem as Item,
  DropdownMenuSeparator as Sep,
} from '../web/ui/dropdown-menu'
import sample from '../purchase.md'
import { display, project, sourceView } from './projection.mjs'

let db, ref, stored
try {
  db = await window.claude?.use('db')
  if (db) {
    ref = db.doc('drafts/purchase')
    stored = (await ref.get()).data()?.source ?? null
  }
} catch {
  db = null
  ref = null
}
const key = 'markdocx.lab.purchase.v1'
const modes = [
  ['编辑', Pencil],
  ['阅读', Eye],
  ['源码', FileCode2],
]
const modeConfig = new Compartment()
function config(read) {
  return [EditorState.readOnly.of(read), EditorView.editable.of(!read)]
}
function Tree({ entries, jump }) {
  const roots = [],
    parents = []
  entries.forEach((e) => {
    while (parents.length && parents.at(-1).level >= e.level) parents.pop()
    const item = { ...e, children: [] }
    ;(parents.at(-1)?.children || roots).push(item)
    parents.push(item)
  })
  const list = (items) => (
    <ul>
      {items.map((e) => (
        <li key={e.pos}>
          <Button variant="ghost" onClick={() => jump(e.pos)}>
            {e.title}
          </Button>
          {e.children.length > 0 && list(e.children)}
        </li>
      ))}
    </ul>
  )
  return <nav className="doc-outline">{list(roots)}</nav>
}
function Tool({ name, icon: Icon, action, ...props }) {
  return (
    <Button
      type="button"
      size="icon"
      variant="ghost"
      aria-label={name}
      title={name}
      onMouseDown={(e) => e.preventDefault()}
      onClick={action}
      {...props}
    >
      <Icon />
    </Button>
  )
}
function Lab() {
  const [sidebar, toggle] = useState(innerWidth >= 960),
    [mode, setMode] = useState(0),
    [scale, zoom] = useState(1)
  const [outline, setOutline] = useState([]),
    [saved, status] = useState('本地体验副本'),
    [error, fail] = useState(''),
    [depth, depths] = useState([0, 0])
  const [ready, setReady] = useState(false)
  const mount = useRef(),
    api = useRef({}),
    read = mode === 1
  const formats = [
    ['加粗', Bold, '**'],
    ['斜体', Italic, '*'],
    ['删除线', Strikethrough, '~~'],
    ['行内代码', Code, '\x60'],
  ]
  useEffect(() => {
    let initial = sample,
      active = 0,
      timer,
      seq = 0,
      result,
      busy = false,
      dirty = false,
      conflict = false,
      base = null
    try {
      base = ref ? stored : localStorage.getItem(key)
      initial = base ?? sample
      if (base !== null) status('已恢复本机草稿')
    } catch {
      status('仅本次会话')
    }
    const url = URL.createObjectURL(
      new Blob([WORKER_SOURCE], { type: 'text/javascript' }),
    )
    const worker = new Worker(url)
    let writing = false
    const onStorage = (e) => {
      if (e.key === key && e.newValue !== base) {
        conflict = true
        status('其他标签已更新 · 请下载副本')
      }
    }
    async function save() {
      if (!dirty || conflict || view.composing || writing) return
      if (ref) {
        const next = view.state.doc.toString()
        writing = true
        try {
          await db.runTransaction(async (tx) => {
            const before = (await tx.get(ref)).data()?.source ?? null
            if (before !== base) {
              conflict = true
              throw Error('conflict')
            }
            tx.set(ref, { source: next })
          })
          base = next
          dirty = view.state.doc.toString() !== next
          if (!dirty) status('已存到本机')
          else schedule()
        } catch {
          status(
            conflict ? '其他标签已更新 · 请下载副本' : '未保存 · 请下载副本',
          )
        } finally {
          writing = false
        }
        return
      }
      try {
        if (localStorage.getItem(key) !== base) {
          conflict = true
          status('其他标签已更新 · 请下载副本')
          return
        }
        const next = view.state.doc.toString()
        localStorage.setItem(key, next)
        base = next
        dirty = false
        status('已存到本机')
      } catch {
        status('未保存 · 请下载副本')
      }
    }
    function parse() {
      clearTimeout(timer)
      if (busy || view.composing) return
      save()
      busy = true
      worker.postMessage({ seq, source: view.state.doc.toString() })
    }
    function schedule() {
      clearTimeout(timer)
      timer = setTimeout(parse, 150)
    }
    function show() {
      if (!result || view.composing) return
      const p = project(view.state.doc, result, !view.state.readOnly)
      setOutline(p.outline)
      view.dispatch({ effects: active === 2 ? sourceView() : p.effect })
    }
    function format(mark) {
      if (view.state.readOnly || view.composing) return false
      const { from, to } = view.state.selection.main,
        doc = view.state.doc
      const text = doc.sliceString(from, to)
      if (!text || text.includes('\n')) {
        status('请先选择一段行内文字')
        view.focus()
        return true
      }
      const n = mark.length
      const wrapped =
        from >= n &&
        doc.sliceString(from - n, from) === mark &&
        doc.sliceString(to, to + n) === mark
      const start = wrapped ? from - n : from + n
      view.dispatch({
        changes: {
          from: wrapped ? from - n : from,
          to: wrapped ? to + n : to,
          insert: wrapped ? text : mark + text + mark,
        },
        selection: { anchor: start, head: start + text.length },
        annotations: isolateHistory.of('full'),
      })
      view.focus()
      return true
    }
    const view = new EditorView({
      parent: mount.current,
      state: EditorState.create({
        doc: initial,
        extensions: [
          history(),
          display,
          modeConfig.of(config(false)),
          EditorView.lineWrapping,
          EditorView.contentAttributes.of({
            'aria-label': '采购报告正文',
            spellcheck: 'false',
          }),
          keymap.of([
            { key: 'Mod-b', run: () => format('**') },
            { key: 'Mod-i', run: () => format('*') },
            {
              key: 'Mod-s',
              run: () => {
                save()
                return true
              },
            },
            ...historyKeymap,
            ...defaultKeymap,
          ]),
          EditorView.domEventHandlers({
            compositionend: () => {
              schedule()
              return false
            },
          }),
          EditorView.updateListener.of((u) => {
            if (!u.docChanged) return
            seq++
            result = null
            dirty = true
            depths([undoDepth(u.state), redoDepth(u.state)])
            status(conflict ? '请下载副本' : '保存中…')
            schedule()
          }),
        ],
      }),
    })
    worker.onmessage = ({ data }) => {
      busy = false
      if (data.seq !== seq) {
        schedule()
        return
      }
      if (data.error) {
        fail(data.error)
        view.dispatch({ effects: sourceView() })
        return
      }
      result = data
      fail('')
      show()
      setReady(true)
    }
    worker.onerror = (e) => {
      busy = false
      fail('排版引擎未加载，请刷新。源码可继续编辑。' + e.message)
    }
    function replace(from, to, insert) {
      if (view.state.readOnly || view.composing) return
      view.dispatch({
        changes: { from, to, insert },
        selection: { anchor: from + insert.length },
        annotations: isolateHistory.of('full'),
        scrollIntoView: true,
      })
      view.focus()
    }
    api.current = {
      format,
      step: (fn) => {
        if (!view.state.readOnly && !view.composing) {
          fn(view)
          view.focus()
        }
      },
      switchTo: (m) => {
        if (view.composing) return
        const y = scrollY
        active = m
        setMode(m)
        view.dispatch({
          effects: [modeConfig.reconfigure(config(m === 1)), sourceView()],
        })
        show()
        requestAnimationFrame(() => scrollTo(0, y))
      },
      jump: (pos) => {
        if (!result) return
        if (innerWidth < 960) toggle(false)
        view.dispatch({
          effects: EditorView.scrollIntoView(pos, { y: 'start', yMargin: 84 }),
        })
      },
      heading: () => {
        const row = view.state.doc.lineAt(view.state.selection.main.head)
        const prefix = row.text.match(/^#{1,6} /)?.[0] || ''
        replace(
          row.from,
          row.from + prefix.length,
          prefix === '## ' ? '' : '## ',
        )
      },
      insert: () => {
        const at = view.state.doc.lineAt(view.state.selection.main.head).to
        replace(at, at, '\n\n| 项目 | 数量 |\n| --- | --- |\n| 样品 | 1 |\n\n')
      },
      download: () => {
        save()
        const a = document.createElement('a')
        a.download = '包装耗材采购报告-体验副本.md'
        a.href = URL.createObjectURL(
          new Blob([view.state.doc.toString()], {
            type: 'text/markdown;charset=utf-8',
          }),
        )
        a.click()
        setTimeout(() => URL.revokeObjectURL(a.href), 2000)
      },
      reset: () => {
        if (confirm('将本机体验副本恢复为采购报告示例？本次操作可以撤销。')) {
          view.dispatch({
            changes: { from: 0, to: view.state.doc.length, insert: sample },
            selection: { anchor: 0 },
            annotations: isolateHistory.of('full'),
          })
          scrollTo(0, 0)
        }
      },
    }
    const onHide = () => {
      if (document.hidden) save()
    }
    document.addEventListener('visibilitychange', onHide)
    window.addEventListener('storage', onStorage)
    window.addEventListener('pagehide', save)
    parse()
    return () => {
      document.removeEventListener('visibilitychange', onHide)
      clearTimeout(timer)
      worker.terminate()
      URL.revokeObjectURL(url)
      window.removeEventListener('storage', onStorage)
      window.removeEventListener('pagehide', save)
      view.destroy()
    }
  }, [])
  const menu = (name, trigger, children) => (
    <Menu>
      <Trigger asChild>
        <Button
          title={name}
          aria-label={name}
          size="icon"
          variant="ghost"
          className={name === '文稿模式' ? 'mode' : ''}
        >
          {trigger}
        </Button>
      </Trigger>
      <Items align="end" onCloseAutoFocus={(e) => e.preventDefault()}>
        {children}
      </Items>
    </Menu>
  )
  return (
    <div data-ready={ready && !error}>
      <header className="reader">
        <Tool
          id="toc"
          name="文稿目录"
          icon={PanelLeft}
          aria-expanded={sidebar}
          action={() => toggle(!sidebar)}
        />
        <b className="min-w-0 flex-1 truncate text-sm">
          {outline[0]?.title || '包装耗材采购报告'}
        </b>
        <small role="status" className="save">
          {saved}
        </small>
        {!read && (
          <>
            <div className="pill">
              <Tool
                name="撤销"
                icon={Undo2}
                disabled={!depth[0]}
                action={() => api.current.step(undo)}
              />
              <Tool
                name="重做"
                icon={Redo2}
                disabled={!depth[1]}
                action={() => api.current.step(redo)}
              />
            </div>
            <div className="pill edit">
              <Tool
                name="二级标题"
                icon={Heading2}
                action={() => api.current.heading()}
              />
              {formats.map(([name, icon, m]) => (
                <Tool
                  key={m}
                  name={name}
                  icon={icon}
                  action={() => api.current.format(m)}
                />
              ))}
              <Tool
                name="插入表格"
                icon={Table}
                action={() => api.current.insert()}
              />
            </div>
          </>
        )}
        <div className="pill">
          {menu(
            '文稿模式',
            <>
              {modes[mode][0]}
              <ChevronDown />
            </>,
            modes.map(([label, I], i) => (
              <Item key={i} onSelect={() => api.current.switchTo(i)}>
                <I />
                {label}
                {i === mode && <Check />}
              </Item>
            )),
          )}
        </div>
        <select
          className="pair"
          aria-label="缩放"
          value={scale}
          onChange={(e) => zoom(+e.target.value)}
        >
          {[0.75, 1, 1.25, 1.5, 2].map((v) => (
            <option key={v} value={v}>
              {v * 100}%
            </option>
          ))}
        </select>
        <div className="pill">
          <Appearance />
        </div>
        <div className="pill">
          {menu(
            '文稿操作',
            <Ellipsis />,
            <>
              <div className="px-2 py-1 text-xs text-muted-foreground">
                {saved}
              </div>
              <Sep />
              {!read && (
                <>
                  <Item onSelect={() => api.current.heading()}>
                    <Heading2 />
                    二级标题
                  </Item>
                  {formats.map(([label, I, m]) => (
                    <Item key={m} onSelect={() => api.current.format(m)}>
                      <I />
                      {label}
                    </Item>
                  ))}
                  <Item onSelect={() => api.current.insert()}>
                    <Table />
                    插入表格
                  </Item>
                  <Sep />
                </>
              )}
              <Item onSelect={() => api.current.download()}>
                <Download />
                下载 Markdown 副本
              </Item>
              {!read && (
                <Item onSelect={() => api.current.reset()}>
                  <RotateCcw />
                  恢复示例
                </Item>
              )}
            </>,
          )}
        </div>
      </header>
      <main className="layout">
        <aside hidden={!sidebar}>
          <b>文稿目录</b>
          <Tree entries={outline} jump={(p) => api.current.jump(p)} />
        </aside>
        <article
          style={{ '--scale': scale }}
          className={mode === 2 ? 'source' : ''}
        >
          {error && <p role="alert">{error}</p>}
          {!ready && !error && <p className="hint">正在排版…</p>}
          <div
            ref={mount}
            style={{ visibility: ready || error ? 'visible' : 'hidden' }}
          />
          <footer>MarkDocX　/　在线编辑体验　·　修改仅保留在本机</footer>
        </article>
      </main>
    </div>
  )
}
createRoot(document.getElementById('app')).render(<Lab />)

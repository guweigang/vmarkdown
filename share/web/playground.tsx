import React, { useState, useMemo, useRef } from 'react'
import {
  Home,
  Table2,
  ChartColumn,


  Undo2,
  Redo2,
  Trash2,
  Plus,
  RotateCcw,
  Check,
  X,
  MessageSquareText,
} from 'lucide-react'
import { Dashboard } from '../web/chart'
import { Button } from '../web/ui/button'

type Doc = Record<string, string[]>
type Version = { base: Doc; draft: Doc }
const row = (key: string) => key.startsWith('r')
function seed(report: string): Version {
  const draft: Doc = {}
  report
    .split('\n')
    .filter(Boolean)
    .forEach((line, i) => {
      if (line.startsWith('|')) {
        const cols = line
          .split('|')
          .slice(1, -1)
          .map((x) => x.trim())
        if (/^\d+$/.test(cols[1])) draft['r' + i] = cols.slice(0, 3)
      } else
        draft['p' + i] = [
          line
            .replace(/^(#+|>) /, '')
            .replace(/^本次计划采购.*?元。|^We plan to buy.*?tax\. /, ''),
        ]
    })
  draft.chart = ['column']
  const last = Object.keys(draft)
    .filter((k) => k.startsWith('p'))
    .pop()!
  return {
    base: { ...draft, [last]: [draft[last][0].replace('30', '45')] },
    draft,
  }
}
function amount([, qty, unit]: string[]) {
  if (!/^\d{1,6}$/.test(qty) || !/^\d{1,7}(\.\d{1,2})?$/.test(unit)) return null
  return Number(qty) * Math.round(Number(unit) * 100)
}
const money = (n: number) =>
  (n / 100).toLocaleString('en-US', { maximumFractionDigits: 2 })
function total(doc: Doc) {
  let sum = 0
  for (const k of Object.keys(doc).filter(row)) {
    const n = amount(doc[k])
    if (n === null || !Number.isSafeInteger(sum + n)) return '—'
    sum += n
  }
  return money(sum)
}
// Per-page memory only. Keep the two language samples separate and never send drafts.
type Notes = Record<string, { text: string; done: boolean; replies: string[] }>
const sessions = new Map<
  string,
  { current: Version; past: Version[]; future: Version[]; notes: Notes }
>()
let serial = 0
import {Reader} from './reader'
import sample from '../purchase.md'
import styles from './playground.css'
const english = `# Packaging supplies report
> Procurement · Quarterly replenishment
We plan to buy 10 cartons and 5 rolls of tape for ¥1,300 including tax. The first batch passed inspection. The second will arrive with a quality report.
## 1. Supplier quote
| Item | Qty | Unit (¥) | Total (¥) |
|---|---|---|---|
| Cartons | 10 | 120 | 1,200 |
| Tape | 5 | 20 | 100 |
| Total | | | 1,300 |
## 2. Acceptance
Check the quantity, material and labels on a sample from each batch. Packaging must resist moisture and pressure.
Warehouse and procurement staff sign off together and file this report with the original quote.
## 3. Payment terms
Payment is due within 30 days of acceptance and receipt of the invoice. Procurement must resolve any discrepancies and supply supporting records first.`

export function Playground(){
  const en=new URLSearchParams(location.search).get('lang')==='en'
  const t=(a:string,b:string)=>en?b:a
  const report=en?english:sample
  const pendingFocus = useRef('')
  const initial = useMemo(() => seed(report), [report])
  const session = sessions.get(report)
  const [{ base, draft }, set] = useState(session?.current ?? initial)
  const past = useRef<Version[]>(session?.past ?? []),
    future = useRef<Version[]>(session?.future ?? []),
    typing = useRef('')
  const [reset, ask] = useState(false),
    [review, show] = useState(() => !matchMedia('(max-width:800px)').matches)
  const [notes, comment] = useState<Notes>(session?.notes ?? {})
  React.useLayoutEffect(() => {
    if (pendingFocus.current) {
      document
        .querySelector<HTMLInputElement>(
          '#field-' + pendingFocus.current + ' input',
        )
        ?.focus()
      pendingFocus.current = ''
    }
    sessions.set(report, {
      current: { base, draft },
      past: past.current,
      future: future.current,
      notes,
    })
  }, [base, draft, notes])
  React.useLayoutEffect(() => {
    if (CSS.supports('field-sizing', 'content')) return
    const fit = () =>
      document
        .querySelectorAll<HTMLTextAreaElement>('.play article textarea')
        .forEach((el) => {
          el.style.height = 'auto'
          el.style.height = el.scrollHeight + 'px'
        })
    fit()
    window.addEventListener('resize', fit)
    return () => window.removeEventListener('resize', fit)
  }, [draft])
  const [target, select] = useState('p0'),
    [chat, toggle] = useState(false)
  const note = notes[target] || { text: '', done: false, replies: [] }
  const patch = (props: Partial<typeof note>) =>
    comment({ ...notes, [target]: { ...note, ...props } })
  function commit(next: Version, field = '') {
    if (!field || typing.current !== field)
      past.current = [...past.current.slice(-79), { base, draft }]
    typing.current = field
    future.current = []
    set(next)
    ask(false)
  }
  function travel(back: boolean) {
    const from = back ? past : future,
      to = back ? future : past
    if (!from.current.length) return
    typing.current = ''
    to.current.push({ base, draft })
    set(from.current.pop()!)
    ask(false)
  }
  const keys = Array.from(
    new Set([...Object.keys(base), ...Object.keys(draft)]),
  ).sort((a, b) => a.localeCompare(b, 'en', { numeric: true }))
  const changes = keys.filter(
    (k) => JSON.stringify(base[k]) !== JSON.stringify(draft[k]),
  )
  const rows = keys.filter((k) => row(k) && draft[k])
  const types = {
    column: t('柱状图', 'Columns'),
    donut: t('环形图', 'Donut'),
    bar: t('条形图', 'Bars'),
    line: t('折线图', 'Line'),
  }
  const chart = useMemo(
    () => [
      {
        kind: 'chart',
        value: draft.chart[0],
        xs: [],
        sources: rows.map((k) => k + '-amount'),
        points: rows.map((k) => ({
          label: draft[k][0] || '—',
          value: String((amount(draft[k]) ?? 0) / 100),
        })),
      },
    ],
    [draft],
  )
  function decide(k: string, accept: boolean) {
    const copy = { ...(accept ? base : draft) }
    const source = accept ? draft : base
    if (source[k]) copy[k] = source[k]
    else delete copy[k]
    // Preserve the order of restored rows after a rejected deletion.
    const ordered = Object.fromEntries(
      keys.filter((id) => copy[id]).map((id) => [id, copy[id]]),
    )
    commit(accept ? { base: ordered, draft } : { base, draft: ordered })
  }
  function edit(k: string, index: number, value: string) {
    const cells = draft[k].slice()
    cells[index] = value
    commit({ base, draft: { ...draft, [k]: cells } }, k + ':' + index)
  }
  function locate(k: string) {
    if (matchMedia('(max-width:800px)').matches) show(false)
    requestAnimationFrame(() =>
      document
        .getElementById('field-' + k)
        ?.scrollIntoView({ block: 'center' }),
    )
  }
  const lines = report.split('\n').filter(Boolean)
  const headings = lines
    .find((l) => l.startsWith('|'))!
    .split('|')
    .slice(1, -1)
  function label(k: string) {
    return k === 'chart'
      ? t('图表', 'Chart')
      : row(k)
        ? (draft[k] || base[k])[0] || t('明细', 'Item')
        : lines
            .slice(0, Number(k.slice(1)) + 1)
            .reverse()
            .find((l) => l.startsWith('#'))!
            .replace(/^#+ /, '') +
          ' · L' +
          (Number(k.slice(1)) + 1)
  }
  function describe(k: string, d: Doc) {
    const v = d[k]
    if (!v) return '∅'
    if (k === 'chart') return types[v[0]]
    if (!row(k)) return v[0] || '∅'
    const n = amount(v)
    return (
      v[0] + ' · ' + v[1] + ' × ' + v[2] + ' = ' + (n === null ? '—' : money(n))
    )
  }
  function button(
    name: string,
    action: () => void,
    icon: React.ReactNode,
    disabled = false,
  ) {
    return (
      <button
        type="button"
        title={name}
        aria-label={name}
        onClick={action}
        disabled={disabled}
      >
        {icon}
      </button>
    )
  }
  const invalid = total(draft) === '—'
  const sum = t('合计', 'Total')
  function download() {
    const escapeCell = (v: string) =>
      v.replaceAll('\\', '\\\\').replaceAll('|', '\\|')
    const table = [
      lines.find((l) => l.startsWith('|')),
      '|---|---:|---:|---:|',
      ...rows.map(
        (id) =>
          '| ' +
          [...draft[id], money(amount(draft[id])!)]
            .map(escapeCell)
            .join(' | ') +
          ' |',
      ),
      '| ' + sum + ' | | | ' + total(draft) + ' |',
    ].join('\n')
    const text = lines
      .map((line, i) =>
        line.startsWith('|')
          ? lines[i - 1]?.startsWith('|')
            ? ''
            : table
          : (line.match(/^(#+|>) /)?.[0] ?? '') + draft['p' + i][0],
      )
      .filter(Boolean)
      .join('\n\n')
    const a = document.createElement('a')
    a.href = URL.createObjectURL(
      new Blob([text], { type: 'text/markdown;charset=utf-8' }),
    )
    a.download = 'MarkDocX-playground.md'
    a.click()
    setTimeout(() => URL.revokeObjectURL(a.href), 1000)
  }
  const doc={title:draft.p0[0]||'Playground',blocks:lines.map((line,i)=>[line.startsWith('##')?'h2':line.startsWith('#')?'h1':'p', draft['p'+i]?.[0]||''])}
  const dirty = (k: string) => (changes.includes(k) ? 'changed' : '')
  return (
    <div
      className="play"
      onKeyDown={(e) => {
        if (
          (e.metaKey || e.ctrlKey) &&
          e.key.toLowerCase() === 'z' &&
          !e.nativeEvent.isComposing &&
          !(e.target as HTMLElement).closest('aside')
        ) {
          e.preventDefault()
          travel(!e.shiftKey)
        }
      }}
    >

      <style>{styles}</style>
      <Reader doc={doc} editor={{t,download,invalid, canUndo:!!past.current.length,canRedo:!!future.current.length,
        undo:()=>travel(true), redo:()=>travel(false), reset:()=>ask(true),
        table:()=>locate('table'),chart:()=>locate('chart'), count:changes.length, visible:review,
        review:()=>{show(!review||chat);toggle(false)},close:()=>show(false),
        toolbar:<>
        <div className="playbar">
          {button(t('返回官网','Home'),()=>location.assign('https://markdocx.app/'),<Home/>)}
          <b>Playground</b>
          <div className="compact-tools">
          {button(t('撤销','Undo'),()=>travel(true),<Undo2/>,!past.current.length)}
          {button(t('重做','Redo'),()=>travel(false),<Redo2/>,!future.current.length)}
          {button(t('定位报价表','Go to table'),()=>locate('table'),<Table2/>)}
          {button(t('定位图表','Go to chart'),()=>locate('chart'),<ChartColumn/>)}
          </div>
          {button(t('批注','Comments'),()=>{show(true);toggle(!chat)},<MessageSquareText/>)}
          {button(t('重置','Reset'),()=>ask(!reset),<RotateCcw/>)}
        </div>
      {reset && (
        <div className="reset">
          {t('恢复示例并清空本次修改和批注？', 'Discard changes and comments?')}
          <button onClick={() => ask(false)}>{t('取消', 'Cancel')}</button>
          <button
            onClick={() => {
              past.current = []
              future.current = []
              set({ base: { ...initial.base }, draft: { ...initial.draft } })
              comment({})
              select('p0')
              ask(false)
              toggle(false)
              show(false)
            }}
          >
            {t('恢复示例', 'Restore sample')}
          </button>
        </div>
      )}
      </>}}>
        <article>
          <div className="sheet">
            <div className="hint">
              {t(
                '直接编辑正文和报价，修改自动记为修订。仅本页有效，刷新即重置。',
                'Edit the report or quote directly. Changes are tracked locally until reload.',
              )}
            </div>
            {lines.map((line, i) => {
              const k = 'p' + i
              if (line.startsWith('|'))
                return i === lines.findIndex((l) => l.startsWith('|')) ? (
                  <React.Fragment key={k}>
                    <div className="gridwrap" id="field-table">
                      <table>
                        <thead>
                          <tr>
                            {headings.map((v, j) => (
                              <th key={j}>{v}</th>
                            ))}
                            <th />
                          </tr>
                        </thead>
                        <tbody>
                          {rows.map((id, r) => (
                            <tr
                              key={id}
                              id={'field-' + id}
                              className={dirty(id)}
                            >
                              {draft[id].map((value, c) => (
                                <td key={c}>
                                  <input
                                    aria-label={
                                      headings[c].trim() + ' ' + (r + 1)
                                    }
                                    value={value}
                                    inputMode={
                                      c === 1
                                        ? 'numeric'
                                        : c === 2
                                          ? 'decimal'
                                          : 'text'
                                    }
                                    onFocus={() => select(id)}
                                    onBlur={() => (typing.current = '')}
                                    onChange={(e) =>
                                      edit(id, c, e.target.value)
                                    }
                                  />
                                </td>
                              ))}
                              <td
                                data-field={id + '-amount'}
                                title={'=B' + (r + 2) + '*C' + (r + 2)}
                              >
                                {amount(draft[id]) === null
                                  ? '—'
                                  : money(amount(draft[id])!)}
                              </td>
                              <td>
                                {button(
                                  t('删除行', 'Delete row') + ' ' + (r + 1),
                                  () => {
                                    const copy = { ...draft }
                                    delete copy[id]
                                    commit({ base, draft: copy })
                                  },
                                  <Trash2 />,
                                )}
                              </td>
                            </tr>
                          ))}
                        </tbody>
                        <tfoot>
                          <tr>
                            <td colSpan={3}>{sum} · ¥</td>
                            <td colSpan={2} data-total>
                              {total(draft)}
                            </td>
                          </tr>
                        </tfoot>
                      </table>
                    </div>
                    <button
                      className="add"
                      onClick={() => {
                        const id = 'row' + ++serial
                        commit({
                          base,
                          draft: { ...draft, [id]: ['', '1', '0'] },
                        })
                        pendingFocus.current = id
                      }}
                    >
                      <Plus />
                      {t('添加明细', 'Add row')}
                    </button>
                    {invalid && (
                      <p role="alert">
                        {t(
                          '数量需为 1–6 位非负整数，单价最多 7 位整数和 2 位小数。请核对后查看合计。',
                          'Use up to six digits for quantity and seven digits plus two decimals for price.',
                        )}
                      </p>
                    )}
                    <div className={'plot ' + dirty('chart')} id="field-chart">
                      <div>
                        <strong>
                          {t('采购金额', 'Spend')} · ¥{total(draft)}
                        </strong>
                        <select
                          aria-label={t('图表类型', 'Chart type')}
                          value={draft.chart[0]}
                          onChange={(e) =>
                            commit({
                              base,
                              draft: { ...draft, chart: [e.target.value] },
                            })
                          }
                        >
                          {Object.entries(types).map(([key, v]) => (
                            <option key={key} value={key}>
                              {v}
                            </option>
                          ))}
                        </select>
                      </div>
                      {rows.length > 0 && !invalid && (
                        <Dashboard nodes={chart} />
                      )}
                    </div>
                  </React.Fragment>
                ) : null
              return (
                <React.Fragment key={k}>
                  {i === 2 && (
                    <div className="computed">
                      {t('本期含税报价', 'Total including tax')} ·{' '}
                      <b>¥{total(draft)}</b> · {rows.length}{' '}
                      {t('项明细', 'items')}
                    </div>
                  )}
                  <textarea
                    key={k}
                    rows={1}
                    data-field={[i,-1,-1].join(',')} id={'field-' + k}
                    aria-label={label(k)}
                    className={
                      (i === 0
                        ? 'title'
                        : line.startsWith('#')
                          ? 'sub'
                          : line.startsWith('>')
                            ? 'meta'
                            : 'body') +
                      ' ' +
                      dirty(k)
                    }
                    value={draft[k][0]}
                    onFocus={() => select(k)}
                    onBlur={() => (typing.current = '')}
                    onChange={(e) => edit(k, 0, e.target.value)}
                  />
                </React.Fragment>
              )
            })}
          </div>
        </article>
        {review&&<aside className="play-review">
          <div className="panelhead">
            <b>
              {chat
                ? t('批注', 'Comments')
                : t('修订', 'Review') + ' · ' + changes.length}
            </b>
            {button(
              t('返回文稿', 'Back to document'),
              () => {
                show(false)
                toggle(false)
              },
              <X />,
            )}
          </div>
          {chat ? (
            <>
              <select
                aria-label={t('批注位置', 'Comment location')}
                value={target}
                onChange={(e) => select(e.target.value)}
              >
                {Array.from(new Set([...keys, ...Object.keys(notes)]))
                  .filter((k) => k !== 'chart')
                  .map((k) => (
                    <option key={k} value={k}>
                      {base[k] || draft[k]
                        ? label(k)
                        : t('已删除行', 'Deleted row')}
                    </option>
                  ))}
              </select>
              {note.replies.map((s, i) => (
                <p key={i}>
                  {t('我', 'You')} · {s}
                </p>
              ))}
              {!note.done && (
                <form
                  onSubmit={(e) => {
                    e.preventDefault()
                    if (note.text.trim())
                      patch({
                        text: '',
                        replies: [...note.replies, note.text.trim()],
                      })
                  }}
                >
                  <textarea
                    placeholder={t('输入批注…', 'Comment…')}
                    value={note.text}
                    onChange={(e) => patch({ text: e.target.value })}
                  />
                  <Button disabled={!note.text.trim()}>
                    {t('发送', 'Send')}
                  </Button>
                </form>
              )}
              {note.replies.length > 0 && (
                <button onClick={() => patch({ done: !note.done })}>
                  {note.done
                    ? t('重新打开', 'Reopen')
                    : t('解决讨论', 'Resolve')}
                </button>
              )}
            </>
          ) : (
            <>
              {total(base) !== total(draft) && (
                <div className="impact">
                  {sum} · ¥{total(base)} → ¥{total(draft)}
                </div>
              )}
              {!changes.length && (
                <p>
                  {t(
                    '暂无修订。试试修改数量或付款期限。',
                    'Try changing a quantity or the payment terms.',
                  )}
                </p>
              )}
              {changes.map((k) => (
                <div className="change" key={k}>
                  <button onClick={() => locate(draft[k] ? k : 'chart')}>
                    {label(k)}
                  </button>
                  <del>− {describe(k, base)}</del>
                  <ins>+ {describe(k, draft)}</ins>
                  <div>
                    <button onClick={() => decide(k, false)}>
                      <X />
                      {t('拒绝', 'Reject')}
                    </button>
                    <button
                      disabled={
                        row(k) && !!draft[k] && amount(draft[k]) === null
                      }
                      onClick={() => decide(k, true)}
                    >
                      <Check />
                      {t('接受', 'Accept')}
                    </button>
                  </div>
                </div>
              ))}
            </>
          )}
        </aside>}
      </Reader>
    </div>
  )
}

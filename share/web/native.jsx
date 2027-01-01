import { Scan } from './scan'
import { History } from './history'
import React, { useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import {
  CircleUserRound,
  Globe,
  Lock,
  Search,
  LogOut,
  Settings,
} from 'lucide-react'
import { Action, CopyButton, random } from './common'
import { Button } from './ui/button'
import { Badge } from './ui/badge'
import { Card, CardContent } from './ui/card'
import { Input } from './ui/input'
import { Switch } from './ui/switch'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuTrigger,
} from './ui/dropdown-menu'
import { Paper } from './reader'
import {
  api,
  send,
  snapshot,
  local as t,
  english,
  link,
  date,
} from '../browser'
import logo from '../../assets/markdocx-128.png'

const theme = matchMedia('(prefers-color-scheme:dark)')
const apply = () =>
  document.documentElement.classList.toggle('dark', theme.matches)
apply()
theme.addEventListener('change', apply)
document.documentElement.lang = english ? 'en' : 'zh-CN'

function Copy({ value, code = false }) {
  return (
    <CopyButton
      value={value}
      english={english}
      label={
        code ? t('复制访问码', 'Copy Passcode') : t('复制链接', 'Copy Link')
      }
      write={async (text) => {
        if (!(await send({ op: 'copy', text }))) throw Error()
      }}
    />
  )
}

function Header({ user, logout, login, children }) {
  const name = user?.nickname || user?.account
  const title = name
    ? t('已登录 · ', 'Signed in · ') + name
    : t('未登录 · 登录 MarkDocX', 'Signed out · Sign in')
  return (
    <header className="top" style={{ height: 54, padding: '0 18px' }}>
      <img src={logo} width="30" height="30" alt="" />
      <b className="mr-auto text-base">MarkDocX</b>
      {children}
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            variant="ghost"
            size="icon"
            title={title}
            aria-label={title}
            className="rounded-full border bg-muted p-0.5"
          >
            {user?.avatar ? (
              <img
                className="size-full rounded-full object-cover"
                src={user.avatar}
                alt=""
              />
            ) : name ? (
              <span className="grid size-full place-items-center rounded-full bg-primary font-semibold text-primary-foreground">
                {Array.from(name)[0].toUpperCase()}
              </span>
            ) : (
              <CircleUserRound className="size-5" />
            )}
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end">
          <DropdownMenuLabel className="max-w-52 truncate">
            {name || t('未登录', 'Signed out')}
          </DropdownMenuLabel>
          {!user && login && (
            <DropdownMenuItem onSelect={login}>
              {t('在浏览器登录', 'Sign In with Browser')}
            </DropdownMenuItem>
          )}
          <DropdownMenuItem onSelect={() => send({ op: 'accountCenter' })}>
            <Settings />
            {t('浏览器账号中心', 'Account in Browser')}
          </DropdownMenuItem>
          {user && (
            <DropdownMenuItem onSelect={logout}>
              <LogOut />
              {t('退出登录', 'Sign Out')}
            </DropdownMenuItem>
          )}
        </DropdownMenuContent>
      </DropdownMenu>
    </header>
  )
}

function Pair({ initial, done }) {
  return (
    <>
      <Header />
      <main className="mx-auto grid max-w-md gap-2 p-4 text-center">
        <h1 className="text-lg font-semibold">
          {t('扫码登录 MarkDocX', 'Sign in to MarkDocX')}
        </h1>
        <Scan
          mac
          english={english}
          request={api}
          openBrowser={(challenge) => send({ op: 'open', challenge })}
          done={() => {
            if (!initial.loginOnly) done()
          }}
        />
        {initial.loginOnly && (
          <Button variant="ghost" onClick={() => send({ op: 'cancel' })}>
            {t('取消', 'Cancel')}
          </Button>
        )}
        {!initial.loginOnly && initial.legacy && (
          <Action
            variant="outline"
            run={async () => {
              await api('legacy')
              await done()
            }}
          >
            {t('使用本机原账号', 'Use Previous Account')}
          </Action>
        )}
      </main>
    </>
  )
}

function Publish({ row, draft, account, done }) {
  const [locked, protect] = useState(row?.locked ?? true),
    [days, expire] = useState(7),
    [review, allow] = useState(!!row?.review), [include, setInclude] = useState(false)
  async function publish() {
    if (
      !locked &&
      !(await send({
        op: 'confirm',
        message: t(
          '任何获得链接的人都可以阅读此快照，确认继续？',
          'Anyone with the link can read this snapshot. Continue?',
        ),
      }))
    )
      return
    const id = row?.id || random(),
      code = locked ? random() : ''
    const result = await api(row ? 'update' : 'create', {
      expected: account,
      id,
      code,
      days,
      review,
      ...(row ? { revision: row.revision } : { doc: {...draft.doc,suggestions: review && include ? draft.doc.suggestions : undefined} }),
    })
    done({ ...result, id, code, review })
  }
  return (
    <>
      <Card>
        <CardContent className="grid gap-4">
          <b className="break-all">
            {row?.title || t('分享当前文稿', 'Share This Document')}
          </b>
          <div className="grid grid-cols-2 gap-4">
            <label>
              {t('访问权限', 'Access')}
              <select
                className="bg-card"
                value={+locked}
                onChange={(e) => protect(e.target.value === '1')}
              >
                <option value="1">
                  {t('访问码保护', 'Passcode required')}
                </option>
                <option value="0">
                  {t('持链接可查看', 'Anyone with the link')}
                </option>
              </select>
            </label>
            <label>
              {t('有效期', 'Expires in')}
              <select
                className="bg-card"
                value={days}
                onChange={(e) => expire(+e.target.value)}
              >
                {[1, 7, 30].map((n) => (
                  <option key={n} value={n}>
                    {n + t(' 天', n === 1 ? ' day' : ' days')}
                  </option>
                ))}
              </select>
            </label>
          </div>
          <label className="flex items-center justify-between">
            {t('允许登录用户批注', 'Allow signed-in readers to comment')}
            <Switch checked={review} onCheckedChange={v=>{allow(v);if(!v)setInclude(false)}} />
          </label>
          {review && !!draft?.doc.suggestions?.length && <>
            <label className="flex items-center justify-between">
              {t('附带 AI 建议','Include AI suggestions')} ({draft.doc.suggestions.length})
              <Switch checked={include} onCheckedChange={setInclude}/>
            </label>
            <p className="hint">{t('建议值将包含在阅读快照中。登录后可表态，由你最终决定。','Readers can see proposed values. Signed-in readers may vote. You decide.')}</p>
          </>}
          {review && (
            <p className="hint">
              {t(
                '有阅读权限的登录用户可查看全部讨论并回复。',
                'Signed-in readers can see all discussions and reply.',
              )}
            </p>
          )}
          <p className="hint">
            {row
              ? t(
                  '保存后重新计算有效期，受保护链接将生成新访问码。',
                  'Saving resets expiration and generates a new passcode for protected links.',
                )
              : t(
                  '请确认下方预览。后续修改不会自动发布，未命名文稿请先保存以启用同步。',
                  'Check the preview. Later edits stay private. Save untitled documents first to enable sync.',
                )}
          </p>
          {draft?.omittedSuggestions && (
            <p className="hint">{t(
              '建议超出分享限制或无法定位，本次只分享原稿。',
              'Suggestions exceed limits or cannot be located. Only the original will be shared.',
            )}</p>
          )}
          {!!draft?.missing && (
            <p role="alert">
              {t(
                `有 ${draft.missing} 张图片未包含在分享中，请检查原图路径。`,
                `${draft.missing} ${draft.missing === 1 ? 'image is' : 'images are'} missing from this share. Check the original file paths.`,
              )}
            </p>
          )}
          <Action run={publish}>
            {row
              ? t('保存权限', 'Save Permissions')
              : t('创建分享链接', 'Create Link')}
          </Action>
        </CardContent>
      </Card>
      {draft && <Paper doc={draft.doc} />}
    </>
  )
}

function Receipt({ result, manage }) {
  const { code, id, expires, warning, review } = result
  return (
    <Card>
      <CardContent className="grid justify-items-start gap-4">
        <h1 className="text-xl font-semibold">
          {t('分享链接已生效', 'Link created')}
        </h1>
        <p className="hint">
          {review ? t('可批注', 'Comments enabled') : t('只读', 'Read only')} ·{' '}
          {date(expires)}
        </p>
        {warning && <p role="alert">{warning}</p>}
        <button
          className="link break-all text-left text-primary"
          onClick={() => send({ op: 'open', id })}
        >
          {link(id)}
        </button>
        <Copy value={link(id)} />
        {code && (
          <>
            <b>
              {t(
                '访问码仅显示一次，请分开发送',
                'This passcode appears only once. Send it separately.',
              )}
            </b>
            <div className="link break-all">{code}</div>
            <Copy value={code} code />
          </>
        )}
        <Action run={manage}>{t('管理链接', 'Manage Links')}</Action>
      </CardContent>
    </Card>
  )
}

function Row({ row, account, edit, manage }) {
  const [summary, set] = useState('')
  async function revoke() {
    if (
      !(await send({
        op: 'confirm',
        message:
          t('永久撤销以下链接？', 'Permanently revoke this link?') +
          ' ' +
          row.title,
      }))
    )
      return
    await api('revoke', {
      expected: account,
      id: row.id,
      revision: row.revision,
    })
    await manage()
  }
  const expired = row.expires < Date.now()
  return (
    <div className="grid gap-3 p-4 min-[900px]:grid-cols-[minmax(0,1fr)_auto] min-[900px]:items-center">
      <div className="flex items-center gap-3">
        <div className="grid size-9 place-items-center rounded-lg bg-muted">
          {row.locked ? <Lock size={17} /> : <Globe size={17} />}
        </div>
        <div className="min-w-0 flex-1">
          <b title={row.title} className="block truncate text-sm font-medium">
            {row.title}
          </b>
          <div className="mt-1 text-xs text-muted-foreground">
            {row.locked
              ? t('访问码保护', 'Passcode required')
              : t('持链接可查看', 'Anyone with the link')}{' '}
            · {date(row.expires)}
          </div>
        </div>
        <Badge variant="secondary">
          {row.revoked
            ? t('已撤销', 'Revoked')
            : expired
              ? t('已过期', 'Expired')
              : row.review
                ? t('可批注', 'Comments')
                : t('只读', 'Read only')}
        </Badge>
      </div>
      {(!row.revoked || row.review || row.hasDiscussion) && (
        <div className="flex flex-wrap items-center gap-2">
          {!row.revoked && (
            <>
              <Copy value={link(row.id)} />
              <Button size="sm" variant="outline" onClick={() => edit(row)}>
                {t('权限', 'Permissions')}
              </Button>
            </>
          )}
          <History
            row={row}
            account={account}
            request={api}
            english={english}
          />
          {(row.review || row.hasDiscussion) && (
            <Action
              size="sm"
              variant="outline"
              title={t(
                '原稿打开时自动同步，在线回复和解决操作需确认后发布。',
                'Syncs when open. Replies and resolutions require confirmation.',
              )}
              run={async () => {
                set(t('正在同步…', 'Syncing…'))
                try {
                  set((await api('pull', { id: row.id })).summary)
                } catch (e) {
                  set(e.message)
                }
              }}
            >
              {t('同步到审阅窗格', 'Sync to Review')}
            </Action>
          )}
          {!row.revoked && (
            <Action
              size="sm"
              variant="ghost"
              className="ml-auto text-destructive"
              run={revoke}
            >
              {t('撤销', 'Revoke')}
            </Action>
          )}
        </div>
      )}
      {summary && (
        <p className="hint col-span-full break-all" role="status">
          {summary}
        </p>
      )}
    </div>
  )
}

function App() {
  const [initial, start] = useState(),
    [user, sign] = useState(),
    [draft, preview] = useState(),
    [rows, list] = useState([]),
    [query, search] = useState(''),
    [page, go] = useState('loading'),
    [row, select] = useState(),
    [result, show] = useState(),
    [error, fail] = useState('')
  useEffect(() => {
    window.scrollTo(0, 0)
  }, [page])
  async function manage() {
    const data = await api('list')
    if (data.account !== user.account)
      throw Error(
        t('账号已变化，请重新打开', 'Account changed. Reopen the window.'),
      )
    list(data.rows)
    go('list')
  }
  async function home(content) {
    const info = await api('status')
    const doc = content ? await snapshot(content) : null
    preview(doc)
    if (!doc) list((await api('list')).rows)
    sign(info)
    go(doc ? 'preview' : 'list')
  }
  async function load() {
    fail('')
    try {
      const data = await send({ op: 'initial' })
      start(data)
      if (data.loginOnly) {
        go('login')
        return
      }
      if (data.first)
        try {
          await api('legacy')
        } catch (e) {
          if (e.status !== 403) throw e
        }
      await home(data.content)
    } catch (e) {
      if (e.status === 403) go('login')
      else fail(e.message)
    }
  }
  useEffect(() => {
    load()
  }, [])
  useEffect(() => {
    if (!user) return
    let stale = false
    const refresh = () =>
      api('status')
        .then((info) => {
          if (!stale && info.account === user.account) sign(info)
        })
        .catch(() => {})
    window.addEventListener('mdx-profile', refresh)
    return () => {
      stale = true
      window.removeEventListener('mdx-profile', refresh)
    }
  }, [user?.account])
  if (error)
    return (
      <main className="grid gap-4 p-6">
        <p role="alert">{error}</p>
        <Button onClick={load}>{t('重试', 'Retry')}</Button>
      </main>
    )
  if (page === 'loading')
    return (
      <p className="p-6 text-center text-sm">{t('正在打开…', 'Opening…')}</p>
    )
  if (page === 'login')
    return <Pair initial={initial} done={() => home(initial.content)} />
  const filtered = rows.filter((r) =>
    r.title.toLowerCase().includes(query.trim().toLowerCase()),
  )
  return (
    <>
      <Header
        user={user}
        logout={async () => {
          try {
            await api('logout')
            sign(null)
            list([])
            show(null)
            go('login')
          } catch (e) {
            fail(e.message)
          }
        }}
      >
        {page === 'preview' && (
          <Action variant="outline" size="sm" run={manage}>
            {t('管理链接', 'Manage Links')}
          </Action>
        )}
        {page === 'edit' && (
          <Button variant="outline" size="sm" onClick={() => go('list')}>
            {t('取消', 'Cancel')}
          </Button>
        )}
      </Header>
      <main className="mx-auto max-w-5xl space-y-4 px-5 py-5">
        {page === 'receipt' ? (
          <Receipt result={result} manage={manage} />
        ) : page === 'edit' || page === 'preview' ? (
          <Publish
            account={user.account}
            row={page === 'edit' ? row : null}
            draft={page === 'preview' ? draft : null}
            done={(data) => {
              show(data)
              go('receipt')
            }}
          />
        ) : (
          <>
            <div className="flex items-center justify-between">
              <h1 className="text-xl font-semibold">
                {t('我的分享', 'Shared by Me')}
              </h1>
              {draft && (
                <Button size="sm" onClick={() => go('preview')}>
                  {t('返回当前文稿', 'Back to Document')}
                </Button>
              )}
            </div>
            <div className="relative">
              <Search className="absolute top-2.5 left-3 size-4 text-muted-foreground" />
              <Input
                type="search"
                className="bg-card pl-9"
                placeholder={t('搜索文稿标题', 'Search by title')}
                value={query}
                onChange={(e) => search(e.target.value)}
              />
            </div>
            <Card className="gap-0 divide-y overflow-hidden py-0">
              {!filtered.length && (
                <p className="hint p-10 text-center">
                  {rows.length
                    ? t('没有匹配的文稿', 'No matching documents')
                    : t('尚未创建分享', 'No shared links yet.')}
                </p>
              )}
              {filtered.map((r) => (
                <Row
                  key={r.id}
                  row={r}
                  account={user.account}
                  manage={manage}
                  edit={(item) => {
                    select(item)
                    go('edit')
                  }}
                />
              ))}
            </Card>
          </>
        )}
      </main>
    </>
  )
}
createRoot(document.getElementById('app')).render(<App />)

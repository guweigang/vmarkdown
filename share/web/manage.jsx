import { History } from './history'
import { Pair } from './pair'
import { Account } from './account'
import { Loading } from './common'
import React, { useEffect, useRef, useState } from 'react'
import {
  FileText,
  LogOut,
  Plus,
  Search,
  Trash2,
  Lock,
  Globe,
} from 'lucide-react'
import { Badge } from './ui/badge'
import { Input } from './ui/input'
import { Switch } from './ui/switch'
import { Button } from './ui/button'
import { Card, CardContent } from './ui/card'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
  DialogFooter,
} from './ui/dialog'
import {
  api,
  Brand,
  Gate,
  Login,
  Action,
  Picker,
  CopyButton,
  pair,
  date,
  link,
  random,
} from './common'
import { Paper } from './reader'
import { snapshot, picture } from '../parse'
import {
  Select,
  SelectTrigger,
  SelectContent,
  SelectItem,
  SelectValue,
} from './ui/select'
function Options({ label, value, onChange, items }) {
  return (
    <div className="grid gap-2 text-sm font-medium">
      {label}
      <Select value={String(value)} onValueChange={onChange}>
        <SelectTrigger className="w-full" aria-label={label}>
          <SelectValue />
        </SelectTrigger>
        <SelectContent position="popper">
          {items.map(([v, title]) => (
            <SelectItem key={v} value={String(v)}>
              {title}
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
    </div>
  )
}
function Publish({ row, draft, account, done }) {
  const [access, setAccess] = useState(row?.locked === false ? 'open' : 'pin')
  const [review, toggle] = useState(row?.review || false)
  const [days, setDays] = useState(7)
  const [confirm, setConfirm] = useState(false)
  const publish = async () => {
    const id = row?.id || random(),
      code = access === 'pin' ? random() : ''
    const { expires } = await api(row ? 'update' : 'create', {
      expected: account,
      id,
      doc: draft?.doc,
      revision: row?.revision,
      review,
      days,
      code,
    })
    done({ id, code, expires, review })
  }
  return (
    <div className="grid gap-5">
      <Options
        label="访问权限"
        value={access}
        onChange={setAccess}
        items={[
          ['pin', '访问码保护'],
          ['open', '持链接可查看'],
        ]}
      />
      <Options
        label="有效期"
        value={days}
        onChange={(v) => setDays(+v)}
        items={[1, 7, 30].map((n) => [n, n + ' 天'])}
      />
      <label className="flex justify-between">
        允许登录用户批注
        <Switch
          aria-label="允许登录用户批注"
          checked={review}
          onCheckedChange={toggle}
        />
      </label>
      <p className="hint">
        {review
          ? '有权阅读的登录用户可查看全部历史讨论并回复。'
          : '访客只能阅读快照。'}
        {row
          ? '保存后将重算有效期，受保护链接将生成新访问码。'
          : '原稿后续修改不会自动发布。'}
      </p>
      {draft?.missing > 0 && (
        <p role="alert">{draft.missing} 张图片未包含，请核对预览。</p>
      )}
      <Action run={() => (access === 'open' ? setConfirm(true) : publish())}>
        {row ? '保存权限' : '创建分享链接'}
      </Action>
      <Dialog open={confirm} onOpenChange={setConfirm}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>公开分享快照？</DialogTitle>
            <DialogDescription>
              任何获得链接的人都可以阅读此文稿。
            </DialogDescription>
          </DialogHeader>
          <DialogFooter>
            <Button variant="outline" onClick={() => setConfirm(false)}>
              取消
            </Button>
            <Action run={publish}>确认公开</Action>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
export function Manage() {
  const [data, set] = useState(),
    [error, fail] = useState(),
    [query, search] = useState('')
  const [draft, preview] = useState(),
    [receipt, show] = useState(),
    [modal, open] = useState()
  const pending = useRef(null)
  const [processing, setProcessing] = useState(false)
  const [problem, setProblem] = useState('')
  const cancel = () => {
    pending.current?.abort()
    pending.current = null
    setProcessing(false)
    setProblem('')
  }
  useEffect(() => () => pending.current?.abort(), [])
  async function upload(file, files = [], overrides = new Map()) {
    cancel()
    const job = new AbortController()
    pending.current = job
    setProcessing(true)
    try {
      const result = await snapshot(file, picture, {
        files,
        overrides,
        signal: job.signal,
      })
      if (pending.current === job)
        preview({ ...result, file, files, overrides })
    } catch (e) {
      if (pending.current === job) setProblem(e.message)
    } finally {
      if (pending.current === job) {
        pending.current = null
        setProcessing(false)
      }
    }
  }
  function addImages(e) {
    const files = Array.from(e.currentTarget.files)
    e.currentTarget.value = ''
    if (files.length)
      upload(draft.file, [...draft.files, ...files], draft.overrides)
  }
  const progress = processing ? (
    <div role="status" className="flex items-center gap-2">
      正在本地解析…
      <Button variant="outline" onClick={cancel}>
        停止
      </Button>
    </div>
  ) : (
    problem && <p role="alert">{problem}</p>
  )
  const load = () =>
    api(pair ? 'status' : 'list')
      .then(set)
      .catch(fail)
  useEffect(() => {
    load()
  }, [])
  if (error)
    return error.status === 403 ? (
      pair ? (
        <Pair />
      ) : (
        <Login />
      )
    ) : (
      <Gate title="暂时无法加载" description={error.message}>
        <Button onClick={() => location.reload()}>重试</Button>
      </Gate>
    )
  if (!data) return <Loading>正在加载…</Loading>
  const { account, rows } = data
  if (pair) return <Pair account={account} />
  if (receipt)
    return (
      <Gate
        title="分享链接已生效"
        description={
          (receipt.review ? '可批注' : '只读') +
          ' · 有效至 ' +
          date(receipt.expires)
        }
      >
        <a
          href={link(receipt.id)}
          target="_blank"
          rel="noopener"
          className="link text-primary"
        >
          {link(receipt.id)}
        </a>
        <CopyButton value={link(receipt.id)} />
        {receipt.code && (
          <>
            <b className="text-sm">访问码仅显示一次，请分开发送</b>
            <div className="link">{receipt.code}</div>
            <CopyButton value={receipt.code} label="复制访问码" />
          </>
        )}
        <Button onClick={() => location.reload()}>管理链接</Button>
      </Gate>
    )
  const filtered = rows.filter((r) =>
    r.title.toLowerCase().includes(query.trim().toLowerCase()),
  )
  const row = modal?.row
  return (
    <>
      <header className="top">
        <Brand />
        <Account account={account} />
        <Action
          size="sm"
          variant="ghost"
          run={async () => {
            await api('logout')
            location.reload()
          }}
        >
          <LogOut />
          退出
        </Action>
      </header>
      {draft ? (
        <main className="preview">
          <Card className="self-start">
            <CardContent className="grid gap-5">
              <h1 className="font-semibold">分享当前文稿</h1>
              {progress}
              {draft.unresolved.length > 0 && !processing && (
                <div className="space-y-2">
                  <p className="hint">
                    按原文相对路径补图。图片在子目录时，请选择文稿所在文件夹。
                  </p>
                  <div className="flex flex-wrap gap-2">
                    <label className="cursor-pointer text-sm underline focus-within:ring">
                      补充图片
                      <input
                        className="sr-only"
                        type="file"
                        accept="image/*"
                        multiple
                        onChange={addImages}
                      />
                    </label>
                    <label className="cursor-pointer text-sm underline focus-within:ring">
                      选择资源文件夹
                      <input
                        className="sr-only"
                        type="file"
                        webkitdirectory=""
                        multiple
                        onChange={addImages}
                      />
                    </label>
                  </div>
                  <details>
                    <summary className="cursor-pointer text-sm">
                      逐个指定缺失图片（{draft.unresolved.length}）
                    </summary>
                    {draft.unresolved.map((ref) => (
                      <label key={ref} className="mt-2 block text-sm break-all">
                        {ref}
                        <input
                          type="file"
                          accept="image/*"
                          className="block max-w-full"
                          onChange={(e) => {
                            const image = e.currentTarget.files[0]
                            if (image)
                              upload(
                                draft.file,
                                draft.files,
                                new Map(draft.overrides).set(ref, image),
                              )
                          }}
                        />
                      </label>
                    ))}
                  </details>
                </div>
              )}
              {!processing && (
                <Publish account={account} draft={draft} done={show} />
              )}
              <Button
                variant="ghost"
                onClick={() => {
                  cancel()
                  preview(null)
                }}
              >
                取消
              </Button>
            </CardContent>
          </Card>
          <Paper doc={draft.doc} />
        </main>
      ) : (
        <main className="mx-auto max-w-5xl space-y-6 px-4 py-10 sm:px-8">
          <div className="flex items-center justify-between">
            <h1 className="text-2xl font-semibold">我的分享</h1>
            <Picker
              accept=".md,.mdocx"
              read={(file) => {
                upload(file)
              }}
            >
              <Plus />
              选择文稿…
            </Picker>
          </div>
          {progress}
          <div className="relative">
            <Search className="absolute top-2.5 left-3 size-4 text-muted-foreground" />
            <Input
              value={query}
              onChange={(e) => search(e.target.value)}
              className="bg-card pl-9"
              placeholder="搜索文稿标题"
            />
          </div>
          <Card className="gap-0 divide-y overflow-hidden py-0">
            {!filtered.length && (
              <div className="py-16 text-center text-muted-foreground">
                <FileText className="mx-auto mb-3" />
                {rows.length
                  ? '没有匹配的文稿'
                  : '选择 .md 或 .mdocx 文稿，创建第一条分享链接'}
              </div>
            )}
            {filtered.map((r) => (
              <div key={r.id} className="flex flex-wrap items-center gap-3 p-5">
                <div className="flex size-10 items-center justify-center rounded-lg bg-muted">
                  {r.locked ? <Lock size={18} /> : <Globe size={18} />}
                </div>
                <div className="min-w-0 flex-1">
                  <b className="block truncate font-medium">{r.title}</b>
                  <div className="hint mt-1">
                    {r.locked ? '访问码保护' : '持链接可查看'} ·{' '}
                    {date(r.expires)} 到期
                  </div>
                </div>
                <Badge variant="secondary">
                  {r.revoked
                    ? '已撤销'
                    : r.expires < Date.now()
                      ? '已过期'
                      : r.review
                        ? '可批注'
                        : '只读'}
                </Badge>
                <History row={r} account={account} request={api} />
                {!r.revoked && (
                  <nav className="flex gap-2 max-sm:w-full">
                    <CopyButton value={link(r.id)} />
                    <Button
                      size="sm"
                      variant="outline"
                      onClick={() => open({ row: r })}
                    >
                      权限
                    </Button>
                    <Button
                      size="sm"
                      variant="ghost"
                      className="text-destructive"
                      onClick={() => open({ row: r, revoke: true })}
                    >
                      撤销
                    </Button>
                  </nav>
                )}
              </div>
            ))}
          </Card>
          <Dialog open={!!modal} onOpenChange={(v) => !v && open(null)}>
            <DialogContent>
              <DialogHeader>
                <DialogTitle>
                  {modal?.revoke ? '撤销分享？' : '分享权限'}
                </DialogTitle>
                <DialogDescription className="break-all">
                  {row?.title}
                  {modal?.revoke ? ' 的链接将永久失效。' : ''}
                </DialogDescription>
              </DialogHeader>
              {row &&
                (modal.revoke ? (
                  <DialogFooter>
                    <Button variant="outline" onClick={() => open(null)}>
                      取消
                    </Button>
                    <Action
                      variant="destructive"
                      run={async () => {
                        await api('revoke', {
                          id: row.id,
                          revision: row.revision,
                          expected: account,
                        })
                        open(null)
                        await load()
                      }}
                    >
                      <Trash2 />
                      确认撤销
                    </Action>
                  </DialogFooter>
                ) : (
                  <Publish row={row} account={account} done={show} />
                ))}
            </DialogContent>
          </Dialog>
        </main>
      )}
    </>
  )
}

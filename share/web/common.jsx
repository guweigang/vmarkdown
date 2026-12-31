import { Scan, phoneDevice } from './scan'
import { Input } from './ui/input'
import React, { useState, useRef } from 'react'
import { startRegistration, startAuthentication } from '@simplewebauthn/browser'
import { Button } from './ui/button'
import {
  Card,
  CardContent,
  CardHeader,
  CardTitle,
  CardDescription,
} from './ui/card'
import { KeyRound, Copy, Check, CircleAlert, LoaderCircle } from 'lucide-react'
import logo from '../../assets/markdocx-128.png'
export const id = location.hash.slice(1)
export const pair = /^mac-[0-9a-f]{64}$/.test(id)
  ? id.slice(4)
  : /^web-[0-9a-f]{64}$/.test(id)
    ? id
    : ''
export const random = () =>
  Array.from(crypto.getRandomValues(new Uint8Array(32)), (b) =>
    b.toString(16).padStart(2, '0'),
  ).join('')
export const link = (id) => location.origin + '/#' + id
export const date = (t) =>
  new Date(t).toLocaleString('zh-CN', { hour12: false })
export async function api(op, data = {}) {
  const response = await fetch('/api', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ op, ...data }),
    signal: AbortSignal.timeout(25000),
  })
  if (!response.ok)
    throw Object.assign(
      Error(
        {
          400: '请检查用户名、昵称和头像',
          401: '请核对访问码',
          403:
            data.kind === 'recover'
              ? '请核对用户名和恢复码，或重新生成首次绑定码'
              : '请重新登录或检查权限',
          409:
            data.kind === 'register'
              ? '用户名已被使用'
              : '记录已变化，请刷新后重试',
          410: '链接或授权已过期',
          413: '快照超过容量限制',
        }[response.status] || '操作失败，请稍后重试',
      ),
      { status: response.status },
    )
  return response.json()
}
export async function passkey(kind, expected, fields = {}) {
  const { flow, options } = await api('begin', { kind, expected, ...fields })
  const response = await (
    ['login', 'authorize', 'remove', 'rotate'].includes(kind)
      ? startAuthentication
      : startRegistration
  )({ optionsJSON: options })
  return api('finish', { flow, response })
}
export function Brand() {
  return (
    <a
      href="/"
      className="inline-flex items-center gap-2 font-semibold tracking-tight"
    >
      <img src={logo} alt="" width="34" height="34" />
      MarkDocX
    </a>
  )
}
export function Gate({ title, description, children }) {
  return (
    <main className="gate">
      <Card className="w-full max-w-sm gap-5 p-2 py-8 shadow-lg">
        <CardHeader className="gap-3">
          <Brand />
          <CardTitle className="mt-4 text-xl">{title}</CardTitle>
          <CardDescription className="leading-6">{description}</CardDescription>
        </CardHeader>
        <CardContent className="grid min-w-0 gap-3">{children}</CardContent>
      </Card>
    </main>
  )
}
export function Action({ run, children, ...props }) {
  const [busy, set] = useState(false)
  const [error, fail] = useState('')
  return (
    <>
      <Button
        {...props}
        disabled={busy || props.disabled}
        onClick={async () => {
          set(true)
          fail('')
          try {
            await run()
          } catch (e) {
            fail(e.message)
          } finally {
            set(false)
          }
        }}
      >
        {busy ? <LoaderCircle className="animate-spin" /> : null}
        {children}
      </Button>
      {error && <p role="alert">{error}</p>}
    </>
  )
}
export function Picker({ accept, read, children, variant }) {
  const input = useRef()
  const [error, fail] = useState('')
  const [busy, set] = useState(false)
  return (
    <>
      <input
        ref={input}
        type="file"
        hidden
        accept={accept}
        onChange={async (e) => {
          const file = e.target.files[0]
          e.target.value = ''
          if (!file) return
          set(true)
          fail('')
          try {
            await read(file)
          } catch (err) {
            fail(err.message)
          } finally {
            set(false)
          }
        }}
      />
      <Button
        variant={variant}
        disabled={busy}
        onClick={() => input.current.click()}
      >
        {children}
      </Button>
      {error && <p role="alert">{error}</p>}
    </>
  )
}
export function CopyButton({
  value,
  label = '复制链接',
  write,
  english = false,
}) {
  const [state, setState] = useState('idle')
  const timer = useRef()
  React.useEffect(() => {
    const reset = () =>
      setState((previous) => (previous === 'done' ? 'idle' : previous))
    window.addEventListener('mdx-copy-success', reset)
    return () => {
      clearTimeout(timer.current)
      window.removeEventListener('mdx-copy-success', reset)
    }
  }, [])
  const success = english ? 'Copied' : '已复制',
    failed = english ? 'Retry' : '重试'
  const Icon = {
    idle: Copy,
    busy: LoaderCircle,
    done: Check,
    error: CircleAlert,
  }[state]
  return (
    <Button
      variant="outline"
      size="sm"
      disabled={state === 'busy'}
      onClick={async () => {
        clearTimeout(timer.current)
        setState('busy')
        try {
          if (write) await write(value)
          else await navigator.clipboard.writeText(value)
          window.dispatchEvent(new Event('mdx-copy-success'))
          setState('done')
        } catch {
          setState('error')
        }
        timer.current = setTimeout(() => setState('idle'), 2000)
      }}
    >
      <Icon
        className={
          state === 'done'
            ? 'text-primary'
            : state === 'error'
              ? 'text-destructive'
              : ''
        }
      />
      <span className="grid" aria-live="polite">
        <span className="invisible col-start-1 row-start-1" aria-hidden="true">
          {label}
        </span>
        <span className="col-start-1 row-start-1">
          {state === 'done' ? success : state === 'error' ? failed : label}
        </span>
      </span>
    </Button>
  )
}
export function Secret({ value, temporary = false, done }) {
  return (
    <div className="grid gap-3 text-sm">
      <strong>
        {temporary ? '首次绑定码 · 10 分钟有效' : '请保存新的单次恢复码'}
      </strong>
      <p>
        {temporary
          ? '在自己的 iPhone 上打开 share.markdocx.app/read，选择「使用恢复码或首次绑定码」，填写 guweigang 和下方绑定码。请勿发送给他人。'
          : '仅显示这一次。请单独保存在安全位置。使用后旧设备和旧恢复码会失效。'}
      </p>
      <code className="break-all rounded-md bg-muted p-3 select-all">
        {value}
      </code>
      <CopyButton label="复制" value={value} />
      <Button onClick={done}>{temporary ? '关闭' : '已安全保存，继续'}</Button>
    </div>
  )
}
export function Login() {
  const [mode, change] = useState(
      location.search === '?register' ? 'register' : 'login',
    ),
    [username, user] = useState(''),
    [nickname, nick] = useState(''),
    [code, setCode] = useState(''),
    [secret, show] = useState('')
  const recover = mode === 'recover'
  const sign = async () => {
    const out = await passkey(mode, undefined, {
      username: username.trim(),
      nickname: nickname.trim() || username.trim(),
      code,
    })
    setCode('')
    if (out.recovery) show(out.recovery)
    else location.reload()
  }
  return (
    <Gate
      title={
        secret
          ? '账号已就绪'
          : recover
            ? '恢复或首次绑定'
            : mode === 'register'
              ? '创建账号'
              : '登录 MarkDocX'
      }
      description={
        secret
          ? '请在离开此页前保存恢复码。'
          : recover
            ? '确认新通行密钥后，原有密钥、登录和旧码将失效。取消不会改变原账号。'
            : '使用设备解锁即可，无需邮箱或验证码。'
      }
    >
      {secret ? (
        <Secret value={secret} done={() => location.reload()} />
      ) : mode === 'login' ? (
        <>
          {!phoneDevice && !pair && (
            <Scan request={api} done={() => location.reload()} />
          )}
          <Action
            variant={phoneDevice || pair ? 'default' : 'outline'}
            run={sign}
          >
            <KeyRound />
            使用通行密钥登录
          </Action>
          <Button variant="outline" onClick={() => change('register')}>
            创建账号
          </Button>
          <Button variant="ghost" onClick={() => change('recover')}>
            使用恢复码或首次绑定码
          </Button>
          <details className="mt-3 text-sm text-muted-foreground">
            <summary className="mb-2 cursor-pointer">迁移旧版管理账号</summary>
            <p>
              在原 Mac 上选取 Share.owner，再到账号设置绑定本机或
              iPhone。请勿发送管理文件。
            </p>
            <Picker
              variant="secondary"
              accept=".owner"
              read={async (file) => {
                if (file.size > 100) throw Error('凭证无效')
                await api('legacy', { owner: (await file.text()).trim() })
                location.href = '/read'
              }}
            >
              导入原管理凭证…
            </Picker>
          </details>
        </>
      ) : (
        <>
          <Input
            placeholder="用户名"
            autoComplete="username"
            autoCapitalize="none"
            value={username}
            onChange={(e) => user(e.target.value)}
          />
          <p className="hint">
            字母开头，3–30 位，可含数字、下划线和短横线。用户名设置后不可更改。
          </p>
          {recover ? (
            <Input
              type="password"
              autoComplete="off"
              placeholder="恢复码或首次绑定码"
              value={code}
              onChange={(e) => setCode(e.target.value)}
            />
          ) : (
            <Input
              maxLength={40}
              placeholder="昵称（默认使用用户名）"
              value={nickname}
              onChange={(e) => nick(e.target.value)}
            />
          )}
          <Action
            disabled={
              !/^[a-zA-Z][a-zA-Z0-9_-]{2,29}$/.test(username.trim()) ||
              (recover && !code)
            }
            run={sign}
          >
            {recover ? '验证并绑定新通行密钥' : '创建通行密钥'}
          </Action>
          <Button
            variant="ghost"
            onClick={() => {
              setCode('')
              change('login')
            }}
          >
            返回登录
          </Button>
        </>
      )}
    </Gate>
  )
}
export function Loading({ children }) {
  return (
    <main className="gate">
      <div className="grid justify-items-center gap-4 text-sm text-muted-foreground">
        <Brand />
        <div role="status" className="flex items-center gap-2">
          <LoaderCircle className="size-4 animate-spin" />
          {children}
        </div>
        <Button
          className="slow"
          variant="outline"
          onClick={() => location.reload()}
        >
          重新加载
        </Button>
      </div>
    </main>
  )
}

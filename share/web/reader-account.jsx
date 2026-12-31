import { Scan, phoneDevice } from './scan'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from './ui/dialog'
import { QrCode } from 'lucide-react'
import React, { useEffect, useState } from 'react'
import {
  CircleUserRound,
  KeyRound,
  UserRoundPlus,
  Settings,
  RefreshCw,
} from 'lucide-react'
import { api, passkey } from './common'
import { Button } from './ui/button'
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuTrigger,
  DropdownMenuItem,
  DropdownMenuLabel,
} from './ui/dropdown-menu'

export function ReaderAccount() {
  const [user, setUser] = useState(null)
  const [scan, open] = useState(false)
  function done() {
    open(false)
    window.dispatchEvent(new Event('mdx-session'))
  }
  useEffect(() => {
    const show = () => open(true)
    window.addEventListener('mdx-login', show)
    return () => window.removeEventListener('mdx-login', show)
  }, [])
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  useEffect(() => {
    let sequence = 0
    async function refresh() {
      if (document.hidden) return
      const seq = ++sequence
      try {
        const { account } = await api('status')
        if (seq !== sequence) return
        setUser((prev) => (prev?.account === account ? prev : { account }))
        const profile = await api('profile', { expected: account })
        if (seq === sequence)
          setUser({
            account,
            nickname: profile.nickname,
            avatar: profile.avatar,
          })
      } catch (e) {
        if (seq === sequence)
          setUser(e.status === 403 ? null : { unknown: true })
      }
    }
    refresh()
    document.addEventListener('visibilitychange', refresh)
    window.addEventListener('mdx-session', refresh)
    return () => {
      ++sequence
      document.removeEventListener('visibilitychange', refresh)
      window.removeEventListener('mdx-session', refresh)
    }
  }, [])
  useEffect(() => {
    if (!error) return
    const timer = setTimeout(() => setError(''), 4500)
    return () => clearTimeout(timer)
  }, [error])
  const name = user?.nickname || user?.account
  const label = name
    ? '已登录 · ' + name
    : user?.unknown
      ? '账号状态暂不可用'
      : '未登录 · 登录 MarkDocX'
  async function login() {
    setBusy(true)
    setError('')
    try {
      await passkey('login')
      done()
    } catch (e) {
      setError(
        e.name === 'NotAllowedError'
          ? '登录已取消或超时'
          : '登录未完成，请打开账号中心重试',
      )
    } finally {
      setBusy(false)
    }
  }
  return (
    <>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            className="reader-account"
            variant="ghost"
            size="icon"
            disabled={busy}
            title={label}
            aria-label={label}
          >
            {user?.avatar ? (
              <img src={user.avatar} alt="" />
            ) : name ? (
              <span>{Array.from(name)[0].toUpperCase()}</span>
            ) : (
              <CircleUserRound />
            )}
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="end">
          <DropdownMenuLabel className="max-w-52 truncate">
            {name || (user?.unknown ? label : '未登录')}
          </DropdownMenuLabel>
          {user?.unknown ? (
            <DropdownMenuItem
              onSelect={() => window.dispatchEvent(new Event('mdx-session'))}
            >
              <RefreshCw />
              重新检查
            </DropdownMenuItem>
          ) : (
            !name && (
              <>
                {!phoneDevice && (
                  <DropdownMenuItem onSelect={() => open(true)}>
                    <QrCode />
                    扫码登录
                  </DropdownMenuItem>
                )}
                <DropdownMenuItem onSelect={login}>
                  <KeyRound />
                  使用通行密钥登录
                </DropdownMenuItem>
                <DropdownMenuItem asChild>
                  <a
                    href="/read?register"
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    <UserRoundPlus />
                    创建账号
                  </a>
                </DropdownMenuItem>
              </>
            )
          )}
          <DropdownMenuItem asChild>
            <a href="/read" target="_blank" rel="noopener noreferrer">
              <Settings />
              {name ? '账号与我的分享' : '账号中心与恢复'}
            </a>
          </DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>
      <Dialog open={scan} onOpenChange={open}>
        <DialogContent
          className="max-h-[92dvh] overflow-auto sm:max-w-sm"
          onCloseAutoFocus={(e) => e.preventDefault()}
        >
          <DialogHeader>
            <DialogTitle>扫码登录 MarkDocX</DialogTitle>
            <DialogDescription>请用自己的手机授权此浏览器。</DialogDescription>
          </DialogHeader>
          {scan && <Scan request={api} done={done} />}
          <Button variant="outline" disabled={busy} onClick={login}>
            <KeyRound />
            使用通行密钥登录
          </Button>
          {error && <p role="alert">{error}</p>}
        </DialogContent>
      </Dialog>
      {!scan && error && (
        <div
          role="alert"
          className="fixed top-16 right-4 rounded-md border bg-card p-3 text-sm shadow"
        >
          {error}
        </div>
      )}
    </>
  )
}

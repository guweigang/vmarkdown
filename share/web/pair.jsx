import React, { useEffect, useState } from 'react'
import { QRCodeSVG } from 'qrcode.react'
import { KeyRound, Smartphone } from 'lucide-react'
import { Gate, Action, CopyButton, api, pair, passkey, Login } from './common'
import { Button } from './ui/button'

export function Pair({ account }) {
  const [state, setState] = useState('checking')
  const [offline, setOffline] = useState(false)
  const [other, choose] = useState(false)
  const web = pair.startsWith('web-')
  const phone = web || new URLSearchParams(location.search).has('phone')
  const url = location.origin + '/read?phone=1#mac-' + pair
  const ended = state === 'claimed' || state === 'expired'
  useEffect(() => {
    if (ended || other) return
    let disposed = false,
      timer,
      busy = false
    async function check() {
      clearTimeout(timer)
      if (disposed || busy || document.hidden) return
      busy = true
      let delay = 2000
      try {
        const result = await api('pairStatus', { challenge: pair })
        if (disposed) return
        setOffline(false)
        setState((prev) =>
          prev === 'approved' && result.state === 'pending'
            ? prev
            : result.state,
        )
      } catch {
        if (!disposed) setOffline(true)
        delay = 4000
      } finally {
        busy = false
        if (!disposed) timer = setTimeout(check, delay)
      }
    }
    check()
    document.addEventListener('visibilitychange', check)
    window.addEventListener('pageshow', check)
    return () => {
      disposed = true
      clearTimeout(timer)
      document.removeEventListener('visibilitychange', check)
      window.removeEventListener('pageshow', check)
    }
  }, [ended, other])
  if (other) return <Login />
  const hint = offline ? (
    <p role="status" className="hint">
      网络暂时不可用，正在重试。无需重复扫码。
    </p>
  ) : null
  if (state !== 'pending') {
    const [title, description] = {
      checking: ['正在检查配对状态…', ''],
      approved: [
        '已授权，等待 Mac 领取',
        '请保持 Mac 上的 MarkDocX 登录窗口打开，无需再次扫码。',
      ],
      claimed: [
        'Mac 已领取登录凭证',
        '请回到 MarkDocX 查看右上角的账号。现在可以关闭此页。',
      ],
      expired: [
        '配对已结束',
        '如果 Mac 仍未登录，请在 MarkDocX 重新发起登录。',
      ],
    }[state]
    const browser = {
      approved: ['已授权，等待浏览器登录', '请保持原网页打开，无需重复扫码。'],
      claimed: ['浏览器已登录', '可以关闭此页，返回电脑继续阅读。'],
      expired: ['二维码已失效', '请回到发起登录的网页刷新二维码。'],
    }
    return (
      <Gate
        title={web && browser[state] ? browser[state][0] : title}
        description={web && browser[state] ? browser[state][1] : description}
      >
        {hint}
        {ended && (
          <Button onClick={() => location.replace('/read')}>
            返回账号中心
          </Button>
        )}
      </Gate>
    )
  }
  const confirm = async () => {
    try {
      await api('approve', { expected: account, challenge: pair })
      setState((prev) => (prev === 'pending' ? 'approved' : prev))
    } catch (e) {
      if (e.status !== 410) throw e
      setState((await api('pairStatus', { challenge: pair })).state)
    }
  }
  return (
    <Gate
      title={web ? '登录 MarkDocX 网页版' : '登录 MarkDocX for Mac'}
      description={
        web
          ? '仅授权你本人正在使用的浏览器。请核对电脑上的八位配对码，切勿授权他人发来的二维码。'
          : '只授权你刚刚操作的 Mac。请核对下方配对码与 Mac 应用中的八位码一致。'
      }
    >
      {hint}
      <b className="text-center font-mono text-2xl tracking-widest">
        {pair.slice(web ? 4 : 0, web ? 12 : 8)}
      </b>
      {account ? (
        <>
          <p className="text-center text-sm">当前账号 · {account}</p>
          <Action run={confirm}>
            {web ? '确认登录此浏览器' : '确认登录这台 Mac'}
          </Action>
        </>
      ) : (
        <>
          {!phone && (
            <div className="grid justify-items-center gap-2 rounded-lg border p-3">
              <strong className="flex items-center gap-2 text-sm">
                <Smartphone size={16} />
                远程登录 · 用手机相机扫码
              </strong>
              <QRCodeSVG
                value={url}
                marginSize={4}
                size={196}
                level="M"
                title="MarkDocX 手机授权链接"
                className="max-w-full h-auto rounded-md"
              />
              <p className="hint">
                用手机浏览器打开，在手机上验证并确认。无需靠近
                Mac。请勿转发二维码或链接。
              </p>
              <CopyButton value={url} label="复制手机授权链接" />
            </div>
          )}
          <Action
            variant={phone ? 'default' : 'outline'}
            run={async () => {
              await passkey('login')
              location.reload()
            }}
          >
            <KeyRound />
            {phone ? '用此手机的通行密钥登录' : '在当前设备使用通行密钥'}
          </Action>
        </>
      )}
      <p className="hint">
        请在 3 分钟内确认。超时后请回到发起登录的设备重试。
      </p>
      <Button
        variant="ghost"
        onClick={() => (account ? location.replace('/read') : choose(true))}
      >
        {account ? '取消' : '注册或恢复账号'}
      </Button>
    </Gate>
  )
}

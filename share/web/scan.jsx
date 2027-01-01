import React, { useEffect, useRef, useState } from 'react'
import { QRCodeSVG } from 'qrcode.react'
import { RefreshCw } from 'lucide-react'
import { Button } from './ui/button'

export const phoneDevice =
  /iPhone|iPad|iPod|Android|Mobile/i.test(navigator.userAgent) ||
  matchMedia('(pointer:coarse) and (hover:none)').matches

// Keep the verifier in this effect only. Neither QR nor browser history receives it.
export function Scan({
  request,
  done,
  mac = false,
  english = false,
  openBrowser,
}) {
  const [round, retry] = useState(0),
    [challenge, set] = useState(''),
    [state, status] = useState('loading'),
    [busy, wait] = useState(false)
  const finish = useRef(done)
  finish.current = done
  const t = (zh, en) => (english ? en : zh)
  useEffect(() => {
    let stopped = false,
      verifier,
      timer,
      claimed = false,
      running = false
    set('')
    status('loading')
    const cancel = () => request('cancelPair', { verifier }).catch(() => {})
    async function check() {
      // Switching to the browser can fully occlude the Mac pairing window.
      // Keep claiming there until the request expires or the window closes.
      if (stopped || running || !verifier || claimed || (!mac && document.hidden)) return
      clearTimeout(timer)
      running = true
      try {
        const r = await request(mac ? 'claim' : 'webClaim', { verifier })
        if (stopped) return
        if (!r.pending) {
          claimed = true
          finish.current()
          return
        }
        status('ready')
      } catch (e) {
        if (stopped) return
        if (!mac && (e.status === 409 || e.status === 410 || !e.status)) {
          // A successful cookie response can be followed by a dropped connection.
          const session = await request('status').catch(() => null)
          if (stopped) return
          if (session?.account) {
            finish.current()
            return
          }
        }
        if (e.status === 410) {
          status('expired')
          set('')
          verifier = null
          return
        }
        status('offline')
      } finally {
        running = false
        if (!stopped && !claimed && verifier) timer = setTimeout(check, 2000)
      }
    }
    async function start() {
      try {
        let r
        if (mac) {
          const hex = (b) =>
            Array.from(new Uint8Array(b), (v) =>
              v.toString(16).padStart(2, '0'),
            ).join('')
          const secret = hex(crypto.getRandomValues(new Uint8Array(32)))
          const key = hex(
            await crypto.subtle.digest(
              'SHA-256',
              new TextEncoder().encode(secret),
            ),
          )
          await request('pair', { challenge: key })
          r = { challenge: key, verifier: secret }
        } else r = await request('webPair')
        if (r.signedIn) {
          if (!stopped) finish.current()
          return
        }
        verifier = r.verifier
        if (stopped) {
          cancel()
          return
        }
        set(r.challenge)
        status('ready')
        timer = setTimeout(check, 1600)
      } catch {
        if (!stopped) status('error')
      }
    }
    start()
    document.addEventListener('visibilitychange', check)
    window.addEventListener('online', check)
    return () => {
      stopped = true
      clearTimeout(timer)
      document.removeEventListener('visibilitychange', check)
      window.removeEventListener('online', check)
      if (verifier && !claimed) cancel()
    }
  }, [round, mac, request])
  return (
    <div className="grid justify-items-center gap-2 text-center">
      <div className="grid size-48 place-items-center overflow-hidden rounded-xl border bg-white text-sm text-black">
        {challenge ? (
          <QRCodeSVG
            title="MarkDocX QR"
            value={
              'https://share.markdocx.app/read?phone=1#' +
              (mac ? 'mac-' : '') +
              challenge
            }
            size={190}
            level="M"
            marginSize={4}
          />
        ) : state === 'loading' ? (
          t('正在获取二维码…', 'Loading…')
        ) : state === 'expired' ? (
          t('二维码已过期', 'QR code expired')
        ) : (
          t('暂时无法获取二维码', 'QR code unavailable')
        )}
      </div>
      {challenge && (
        <b className="font-mono text-lg tracking-widest">
          {challenge.replace(/^web-/, '').slice(0, 8)}
        </b>
      )}
      <p className="hint" role="status">
        {state === 'offline'
          ? t('网络中断，正在重试…', 'Reconnecting…')
          : t(
              '手机相机扫码，核对配对码后确认 · 3 分钟有效',
              'Scan and verify the code within 3 minutes.',
            )}
      </p>
      <Button
        size="sm"
        variant="ghost"
        disabled={state === 'loading'}
        onClick={() => retry((n) => n + 1)}
      >
        <RefreshCw />
        {t('刷新二维码', 'Refresh QR Code')}
      </Button>
      {mac && (
        <Button
          variant="outline"
          disabled={!challenge || busy}
          onClick={async () => {
            wait(true)
            try {
              if (!(await openBrowser(challenge))) throw Error()
            } catch {
              status('openError')
            } finally {
              wait(false)
            }
          }}
        >
          {t('在浏览器中登录', 'Sign In with Browser')}
        </Button>
      )}
      {state === 'openError' && (
        <p role="alert">{t('无法打开浏览器', 'Cannot open browser')}</p>
      )}
    </div>
  )
}

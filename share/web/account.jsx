import React, { useState, useEffect } from 'react'
import { Action, api, passkey, Picker, Secret } from './common'
import { Input } from './ui/input'
import { Button } from './ui/button'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from './ui/dialog'

async function square(file) {
  if (
    !/^image\/(jpeg|png|webp)$/.test(file.type) ||
    file.size > 5 * 1024 * 1024
  )
    throw Error('请选择 5 MB 内的 JPEG、PNG 或 WebP 图片')
  const image = await createImageBitmap(file)
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = 128
  const s = Math.min(image.width, image.height)
  canvas
    .getContext('2d')
    .drawImage(
      image,
      (image.width - s) / 2,
      (image.height - s) / 2,
      s,
      s,
      0,
      0,
      128,
      128,
    )
  image.close()
  return canvas.toDataURL('image/jpeg', 0.84)
}

export function Account({ account }) {
  const [opened, open] = useState(false),
    [profile, set] = useState(),
    [out, show] = useState({}),
    [label, name] = useState(''),
    [ticket, grant] = useState(''),
    [notice, say] = useState('')
  const latest = React.useRef(0)
  const load = async () => {
    const seq = ++latest.current
    const data = await api('profile', { expected: account })
    if (seq === latest.current) set(data)
  }
  useEffect(() => {
    const refresh = () => {
      if (!document.hidden && !opened)
        load().catch(() => say('资料加载失败，请刷新重试'))
    }
    refresh()
    window.addEventListener('focus', refresh)
    document.addEventListener('visibilitychange', refresh)
    return () => {
      window.removeEventListener('focus', refresh)
      document.removeEventListener('visibilitychange', refresh)
    }
  }, [account, opened])
  const { username = '', nickname = '', avatar = '', keys = [] } = profile || {}
  const [user, edit] = useState('')
  const first = account === '原始管理员' && profile && !keys.length
  const update = (patch) => {
    ++latest.current
    say('')
    set({ ...profile, ...patch })
  }
  const close = () => {
    grant('')
    show({})
    open(false)
  }
  return (
    <div className="ml-auto min-w-0">
      <Button
        variant="ghost"
        className="max-w-full"
        onClick={() => open(true)}
        aria-label="账号设置"
      >
        {avatar ? (
          <img src={avatar} className="size-7 rounded-full" alt="" />
        ) : (
          <span className="grid size-7 shrink-0 place-items-center rounded-full bg-muted">
            {Array.from(nickname || account)[0]}
          </span>
        )}
        <span className="truncate">
          {first ? '绑定管理员通行密钥' : nickname || account}
        </span>
      </Button>
      <Dialog
        open={opened}
        onOpenChange={(v) => {
          if (!v && !out.recovery) close()
        }}
      >
        <DialogContent className="max-h-[88dvh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>账号设置</DialogTitle>
            <DialogDescription>分享与审阅 · {account}</DialogDescription>
          </DialogHeader>
          {out.recovery || out.code ? (
            <Secret
              value={out.recovery || out.code}
              temporary={!!out.code}
              done={close}
            />
          ) : (
            profile && (
              <>
                <label className="grid gap-1">
                  用户名
                  <Input
                    disabled={!!username}
                    value={username || user}
                    onChange={(e) => edit(e.target.value)}
                    placeholder="字母开头，3–30 位"
                  />
                </label>
                <label className="grid gap-1">
                  昵称
                  <Input
                    value={nickname}
                    maxLength={40}
                    onChange={(e) => update({ nickname: e.target.value })}
                  />
                </label>
                <div className="flex items-center gap-2">
                  {avatar && (
                    <img
                      alt="头像"
                      className="size-10 rounded-full"
                      src={avatar}
                    />
                  )}
                  <Picker
                    accept="image/jpeg,image/png,image/webp"
                    variant="outline"
                    read={async (f) => update({ avatar: await square(f) })}
                  >
                    选择头像
                  </Picker>
                  {avatar && (
                    <Button
                      variant="ghost"
                      onClick={() => update({ avatar: '' })}
                    >
                      移除头像
                    </Button>
                  )}
                </div>
                <Action
                  run={async () => {
                    set(
                      await api('profile', {
                        save: true,
                        previous: profile.revision || '',
                        expected: account,
                        username: username || user,
                        nickname,
                        avatar,
                      }),
                    )
                    say('资料已保存')
                  }}
                >
                  保存资料
                </Action>
                <h3 className="border-t pt-3 font-semibold">通行密钥</h3>
                <p className="hint">
                  同一把密钥可通过系统钥匙串同步到多台设备。独立设备可另加一把。
                </p>
                {keys.map((k, i) => (
                  <div
                    className="flex items-center justify-between gap-2"
                    key={k.id}
                  >
                    <span className="truncate">
                      {i + 1} · {k.label || '已有通行密钥'} · {k.id.slice(-6)}
                    </span>
                    {keys.length > 1 && (
                      <Action
                        variant="outline"
                        run={async () => {
                          if (confirm('移除此密钥并退出其他设备？')) {
                            await passkey('remove', account, { key: k.id })
                            await load()
                          }
                        }}
                      >
                        移除
                      </Action>
                    )}
                  </div>
                ))}
                {first && (
                  <Action
                    variant="outline"
                    run={async () =>
                      show(await api('firstDevice', { expected: account }))
                    }
                  >
                    在远端 iPhone 上首次绑定
                  </Action>
                )}
                {first || ticket ? (
                  <>
                    <Input
                      placeholder="密钥名称，例如个人手机"
                      value={label}
                      maxLength={40}
                      onChange={(e) => name(e.target.value)}
                    />
                    <Action
                      run={async () => {
                        try {
                          show(
                            await passkey(
                              first ? 'bootstrap' : 'bind',
                              account,
                              { ticket, label },
                            ),
                          )
                          await load()
                          say('通行密钥已添加')
                        } finally {
                          grant('')
                        }
                      }}
                    >
                      在此设备创建通行密钥
                    </Action>
                  </>
                ) : (
                  <Action
                    variant="outline"
                    run={async () =>
                      grant((await passkey('authorize', account)).ticket)
                    }
                  >
                    验证并添加通行密钥
                  </Action>
                )}
                {!!keys.length && !!username && (
                  <Action
                    variant="outline"
                    run={async () => {
                      if (confirm('生成后旧恢复码立即失效。继续吗？'))
                        show(await passkey('rotate', account))
                    }}
                  >
                    重新生成恢复码
                  </Action>
                )}
              </>
            )
          )}
          {notice && <p role="status">{notice}</p>}
        </DialogContent>
      </Dialog>
    </div>
  )
}

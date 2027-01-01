import React, { useState } from 'react'
import { MessageSquareText } from 'lucide-react'
import { Action } from './common'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from './ui/dialog'

// This path deliberately never invokes the Mac bridge's pull-and-apply action.
export function History({ row, account, request, english = false }) {
  const [threads, set] = useState(null)
  if (!row.hasDiscussion) return null
  const label = english ? 'Comments' : '查看批注'
  const comment = (m) => (
    <div key={m.id} className="min-w-0">
      <p className="text-xs text-muted-foreground">
        {m.author} ·{' '}
        {new Date(m.created * 1000).toLocaleString(english ? 'en' : 'zh-CN')}
      </p>
      <p className="mt-1 whitespace-pre-wrap text-sm break-words">{m.text}</p>
    </div>
  )
  return (
    <>
      <Action
        variant="outline"
        size="sm"
        run={async () => {
          const result = await request('history', {
            id: row.id,
            expected: account,
          })
          if (!result.owner || result.account !== account)
            throw Error(english ? 'Account changed' : '账号已变化，请重新打开')
          set([...result.threads,...(result.votes||[]).map(v=>({...v,quote:'AI · '+v.label,text:v.approve?'赞成':'反对',replies:[]}))])
        }}
      >
        <MessageSquareText />
        {label}
      </Action>
      <Dialog
        open={threads !== null}
        onOpenChange={(open) => {
          if (!open) set(null)
        }}
      >
        <DialogContent className="max-h-[85dvh] overflow-y-auto [overflow-wrap:anywhere]">
          <DialogHeader>
            <DialogTitle>
              {label} · {threads?.length}
            </DialogTitle>
            <DialogDescription>
              {row.title} ·{' '}
              {english
                ? 'Read only. The source document stays unchanged.'
                : '仅查看，不会修改原稿。'}
            </DialogDescription>
          </DialogHeader>
          {threads?.map((m) => (
            <div key={m.id} className="grid gap-3 border-t pt-4">
              {m.resolved && (
                <span className="hint">{english ? 'Resolved' : '已解决'}</span>
              )}
              {m.quote && (
                <p className="border-l-2 border-primary pl-3 text-sm text-muted-foreground">
                  {m.quote}
                </p>
              )}
              {comment(m)}
              {!!m.replies.length && (
                <div className="ml-3 grid gap-3 border-l pl-3">
                  {m.replies.map(comment)}
                </div>
              )}
            </div>
          ))}
        </DialogContent>
      </Dialog>
    </>
  )
}

// WKWebView only. The AppKit bridge owns the credential and pasteboard.
import { hostSnapshot } from './host-snapshot.mjs'
import { picture } from './picture.mjs'
export const english = window.mdxLocale === 'en'
export const local = (zh, en) => (english ? en : zh)
export const send = (payload) =>
  window.webkit.messageHandlers.share.postMessage(payload)
export const link = (id) => 'https://share.markdocx.app/#' + id
export const date = (t) =>
  new Date(t).toLocaleString(local('zh-CN', 'en'), { hour12: false })
export async function snapshot(content) {
  const result = await hostSnapshot(
    Uint8Array.from(atob(content), (c) => c.charCodeAt(0)),
    picture,
  )
  if (result.doc.suggestions && new Blob([JSON.stringify(result.doc)]).size > 700000) {
    delete result.doc.suggestions
    result.omittedSuggestions = true
  }
  if (new Blob([JSON.stringify(result.doc)]).size > 700000)
    throw Error(
      local(
        '预览超过 700 KB，请减少图片后重试',
        'Preview exceeds 700 KB. Remove some images and try again.',
      ),
    )
  return result
}
export async function api(op, data = {}) {
  const { status, data: result } = await send({
    op: 'api',
    body: { op, ...data },
  })
  if (status !== 200)
    throw Object.assign(
      Error(
        {
          401: local('请核对访问码', 'Check your passcode.'),
          403: local(
            '登录已失效或未获授权，请重新登录',
            'Please sign in again.',
          ),
          409: local(
            '账号或分享记录有变动，请刷新核对',
            'Account or link changed. Refresh and check again.',
          ),
          410: local('链接或授权已过期', 'Link or authorization expired.'),
          413: local('快照超过容量限制', 'Snapshot is too large.'),
        }[status] ||
          local(
            '操作失败，请检查网络后重试',
            'Check your connection and try again.',
          ),
      ),
      { status },
    )
  return result
}

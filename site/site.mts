import { readFileSync } from 'node:fs'
import { join } from 'node:path'
export default function handle(ctx) {
  if (ctx.method !== 'GET' && ctx.method !== 'HEAD') return ctx.text('Method Not Allowed',405)
  if (ctx.path !== '/' && ctx.path !== '/index.html') return ctx.text('Not Found',404)
  const host = key => String(ctx.header(key) || '').toLowerCase().split(':')[0]
  if (['host','x-forwarded-host','x-original-host'].some(key => host(key) === 'share.markdocx.app')) {
    ctx.setHeader('Cache-Control','no-store')
    ctx.setHeader('Location','/read')
    return ctx.text('',302)
  }
  return ctx.html(readFileSync(join(ctx.runtime.moduleRoot,'public','index.html'),'utf8'),200)
}

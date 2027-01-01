import fs from 'node:fs'
import {accountAPI} from './accounts.js'
import {database} from './postgres.mjs'
import snapshot from './server.js'

// The snapshot API is in-process only. Never forward the caller's owner value.
export default async function handle(ctx){
  const root=ctx.runtime.moduleRoot+'/'
  const head=name=>ctx.headers?.[name]??ctx.header(name)??''
  const fail=status=>ctx.json({error:status},status)
  ctx.setHeader('Cache-Control','private, no-store')
  ctx.setHeader('X-Content-Type-Options','nosniff')
  ctx.setHeader('X-Robots-Tag','noindex, nofollow')
  ctx.setHeader('Referrer-Policy','no-referrer')
  ctx.setHeader('X-Frame-Options','DENY')
  ctx.setHeader('Content-Security-Policy',ctx.path==='/host-v2.js'
    ?"default-src 'none'; script-src 'self' 'wasm-unsafe-eval'"
    :"default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; base-uri 'none'; frame-ancestors 'none'; form-action 'none'")
  if(ctx.path.startsWith('/_share'))return fail(404)
  ctx.setHeader('X-MarkDocX-Source','vhttpd')
  ctx.setHeader('X-MarkDocX-Heading-Levels','6')
  if(ctx.path!=='/api'){
    if(!['GET','HEAD'].includes(ctx.method))return fail(405)
    const file=ctx.path==='/read'?'index.html':ctx.path==='/client.js'?'client.js':ctx.path==='/host-v2.js'?'host-v2.js':null
    if(!file)return fail(404)
    const body=ctx.method==='HEAD'?'':fs.readFileSync(root+file,'utf8')
    if(file==='index.html')return ctx.html(body,200)
    ctx.setHeader('Content-Type','text/javascript; charset=utf-8')
    return ctx.text(body,200)
  }
  if(ctx.method!=='POST')return fail(405)
  if(ctx.bodyText('').length>750000)return fail(413)
  if(head('origin') && head('origin')!=='https://share.markdocx.app')return fail(403)
  try{
    const data=ctx.jsonBody({})
    if(fs.existsSync(root+'readonly')&&!['read','check','list','pull','threads','status'].includes(data.op))return fail(503)
    const env={DB:database(ctx.runtime.db),BROKER:Symbol(),LEGACY_HASH:fs.readFileSync(root+'legacy.sha256','utf8').trim()}
    const local=payload=>snapshot({
      runtime:ctx.runtime,method:'POST',path:'/_share/api',
      setHeader(){},bodyText:()=>JSON.stringify(payload),jsonBody:()=>payload,
      json:(body,status)=>Response.json(body,{status}),
    },payload.owner===env.BROKER)
    const pending=[]
    const response=await accountAPI({headers:{get:head},json:async()=>data},env,
      {waitUntil:p=>pending.push(p)},local)
    await Promise.allSettled(pending)
    const cookie=response.headers.get('set-cookie')
    if(cookie)ctx.setHeader('Set-Cookie',cookie)
    return ctx.json(await response.json(),response.status)
  }catch{return fail(503)}
}

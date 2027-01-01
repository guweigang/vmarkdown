import {validSuggestions} from './suggestions.mjs'
import {validCharts} from './charts.mjs'
import fs from 'node:fs'
import {object,digest} from './storage.js'

const valid = x => typeof x==='string' && /^[0-9a-f]{64}$/.test(x)
const text = (x,n) => typeof x==='string' && x.length<=n
const validBlock = b => Array.isArray(b) && b.length===2 &&
  (b[0]==='table' ? Array.isArray(b[1]) && b[1].length<=500 && b[1].every(row=>
    Array.isArray(row)&&row.length<=50&&row.every(v=>text(v,5000))) :
    b[0]==='img' ? text(b[1],600000)&&/^data:image\/jpeg;base64,[a-zA-Z0-9+/]+=*$/.test(b[1]) :
    ['p','h1','h2','h3','h4','h5','h6','blockquote','pre'].includes(b[0])&&text(b[1],30000))

export default async function handle(ctx, trusted=false) {
  const root=ctx.runtime.moduleRoot+'/'
  const read=name=>fs.readFileSync(root+name,'utf8')
  ctx.setHeader('Cache-Control','private, no-store')
  ctx.setHeader('X-Robots-Tag','noindex, nofollow')
  ctx.setHeader('X-Content-Type-Options','nosniff')
  ctx.setHeader('X-Frame-Options','DENY')
  ctx.setHeader('Referrer-Policy','no-referrer')
  if(ctx.method==='GET' && ctx.path==='/_share')return ctx.html(read('index.html'),200)
  if(ctx.method==='GET' && ['/_share/client.js','/_share/host-v2.js'].includes(ctx.path)){
    ctx.setHeader('Content-Type','text/javascript; charset=utf-8')
    return ctx.text(read(ctx.path==='/_share/client.js'?'client.js':'host-v2.js'),200)
  }
  const fail=status=>ctx.json({error:status},status)
  if(ctx.method!=='POST'||ctx.path!=='/_share/api')return fail(404)
  if(ctx.bodyText('').length>740000)return fail(413)
  try {
    const {op,id,owner,code,days,doc,revision}=ctx.jsonBody({})||{}
    const guest=op==='read'||op==='check'
    if(!guest && trusted!==true && (!valid(owner)||digest(owner)!==read('owner.sha256').trim()))return fail(403)
    const folder=root+'data/'
    const load=id=>JSON.parse(read('data/'+id))
    if(op==='list'){
      const rows=fs.readdirSync(folder).filter(valid).map(load).sort((a,b)=>b.created-a.created)
      return ctx.json({rows:rows.map(({pin,...info})=>({...info,locked:!!pin}))},200)
    }
    if(!valid(id))return fail(404)
    const file=folder+id
    const config=()=>JSON.parse(read('u3.json'))
    const save=row=>{
      fs.writeFileSync(file+'.pending',JSON.stringify(row))
      fs.renameSync(file+'.pending',file)
      return ctx.json({ok:true,expires:row.expires},200)
    }
    const pin=code?digest(id+'|'+code):''
    if(guest){
      if(!fs.existsSync(file))return fail(410)
      const row=load(id)
      if(row.revoked||row.expires<=Date.now())return fail(410)
      if(row.pin!==pin && row.pin)return fail(401)
      if(op==='check')return ctx.json({ok:true},200)
      const raw=await object(config(),id)
      const now=load(id)
      if(now.revision!==row.revision||now.expires<=Date.now())return fail(410)
      if(digest(raw)!==row.hash)return fail(503)
      return ctx.json({doc:JSON.parse(raw),expires:row.expires},200)
    }
    if(op==='revoke'||op==='update'){
      if(!fs.existsSync(file))return fail(404)
      const row=load(id)
      if(row.revoked||row.revision!==revision)return fail(409)
      row.revision++
      if(op==='revoke')return save({...row,revoked:true})
      if(![1,7,30].includes(days)||!(code===''||valid(code)))return fail(400)
      return save({...row,pin,expires:Date.now()+days*86400000})
    }
    if(op!=='create'||!text(doc?.title,120)||!doc.title.trim()||!Array.isArray(doc.blocks)||
       !doc.blocks.length||doc.blocks.length>3000||!doc.blocks.every(validBlock)||
       ![1,7,30].includes(days)||!(code===''||valid(code)))return fail(400)
    if(doc.charts && !validCharts(doc.charts,doc.blocks))return fail(400)
    if(doc.suggestions && !validSuggestions(doc.suggestions,doc.blocks))return fail(400)
    const raw=JSON.stringify({title:doc.title,blocks:doc.blocks,...(doc.suggestions?{suggestions:doc.suggestions}:{}),...(doc.charts?{charts:doc.charts}:{})})
    if(Buffer.byteLength(raw)>700000)return fail(413)
    if(fs.existsSync(file)||fs.existsSync(file+'.upload'))return fail(409)
    fs.writeFileSync(file+'.upload','1',{flag:'wx'})
    try {
      await object(config(),id,raw)
      const created=Date.now()
      return save({id,title:doc.title,hash:digest(raw),pin,created,revision:1,expires:created+days*86400000})
    }finally{fs.rmSync(file+'.upload')}
  }catch(e){return fail(503)}
}

import createHost from './generated/host.mjs'
import {unzipSync} from 'fflate'

const decoder = new TextDecoder('utf-8',{fatal:true})
const hash = async data => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',data)), b=>b.toString(16).padStart(2,'0')).join('')
const limit=32*1024*1024

async function unpack(bytes) {
  let total=0
  const names=new Set()
  const parts=unzipSync(bytes,{filter:e=>{
    total+=e.originalSize
    if (!/^(?:manifest\.json|document\.md|reviews\.json|layout\.json|macros\.json|assets\/[a-f0-9]{64}\.(?:png|jpg|gif|webp|bmp|tiff))$/.test(e.name)
      || names.has(e.name) || names.size>=517 || total>limit || e.originalSize>24*1024*1024
      || e.originalSize>1050*Math.max(1,e.size)) throw Error('文稿包含重复、无效或过大的条目。')
    names.add(e.name)
    return true
  }})
  if (!parts['manifest.json'] || !parts['document.md']) throw Error('缺少文稿清单或正文。')
  const m=JSON.parse(decoder.decode(parts['manifest.json']))
  if(m.version!==1 || m.format!=='MarkDocX' || !m.hashes || Object.keys(m.hashes).length+1!==names.size)
    throw Error('不支持的文稿版本或清单。')
  for(const name of names){
    if(name==='manifest.json') continue
    const digest=await hash(parts[name])
    if(digest!==m.hashes[name] || (name.startsWith('assets/') && !name.startsWith('assets/'+digest+'.')))
      throw Error('文稿校验失败，请重新选择原件。')
  }
  return parts
}

function relative(raw){
  let path
  try {path=decodeURIComponent(raw).normalize('NFC')} catch {return}
  if(/^(?:\/|[a-z]+:)|[\\\x00-\x1f]/i.test(path))return
  const parts=path.split('/').filter(s=>s!=='.' && s!=='')
  if(parts.includes('..'))return
  return parts.join('/')
}

function base64(bytes) {
  let s=''
  for(let i=0;i<bytes.length;i+=16384)s+=String.fromCharCode(...bytes.subarray(i,i+16384))
  return btoa(s)
}

export async function project(file,files=[],overrides=new Map()){
  if(file.size>limit)throw Error('文稿超过 32 MB。')
  const bytes=new Uint8Array(await file.arrayBuffer())
  const parts=/\.mdocx$/i.test(file.name)?await unpack(bytes):null
  const md=parts?parts['document.md']:bytes
  if(md.length>2000000 || md.includes(0))throw Error('正文超过 2 MB 或包含无效字符。')
  const lines=[]
  await createHost({arguments:[decoder.decode(md)],print:s=>lines.push(s)})
  const raw=JSON.parse(lines.join('\n'))
  if(raw.error)throw Error(raw.error)
  const chosen=new Map(),keys=new Map()
  for(const f of files){
    const full=(f.webkitRelativePath||f.name).normalize('NFC')
    for(const key of new Set([full,full.slice(full.indexOf('/')+1)]))
      chosen.set(key,chosen.has(key)?null:f)
  }
  let total=0
  raw.assets={}
  const unresolved=new Set()
  for(const block of raw.blocks){
    if(block.kind!=='img') continue
    const ref=block.text
    // Explicit per-reference choices never authorize adjacent paths.
    const explicit=!parts && overrides.get(ref)
    const name=parts?ref:explicit?'\0'+ref:relative(ref)
    if(name && !keys.has(name)){
      if(keys.size>=512)throw Error('分享图片地址过多。')
      const f=explicit || chosen.get(name)
      let data=parts && name.startsWith('assets/')?parts[name]:null
      if(!parts && f && f.size<=24*1024*1024)data=new Uint8Array(await f.arrayBuffer())
      if(data){
        const id=await hash(data)
        if(!raw.assets[id]){
          total+=data.length
          if(total>limit)throw Error('图片总量超过 32 MB。')
          raw.assets[id]=base64(data)
        }
        keys.set(name,id)
      } else keys.set(name,null)
    }
    if(keys.get(name))block.text=keys.get(name)
    else {
      if(!parts && ref && !/^(?:[a-z]+:|\/\/)/i.test(ref))unresolved.add(ref)
      raw.missing++
      block.kind='p'
      block.text='〔图片未包含〕'
    }
  }
  return {raw,unresolved:[...unresolved]}
}

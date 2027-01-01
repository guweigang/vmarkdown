import {sha256} from '@noble/hashes/sha256'
import {hmac} from '@noble/hashes/hmac'
import {bytesToHex, utf8ToBytes} from '@noble/hashes/utils'

const mac = (key, text) => hmac(sha256, key, utf8ToBytes(text))
export const digest = text => bytesToHex(sha256(utf8ToBytes(text)))
export async function object(cfg,id,body) {
  const path='/markdocx/v1/'+id+'.json'
  const method=body===undefined?'GET':'PUT'
  const date=new Date().toISOString().replace(/[:-]|\.\d+/g,'')
  const day=date.slice(0,8)
  const scope=day+'/'+cfg.region+'/s3/aws4_request'
  const hash=digest(body||'')
  const names='host;x-amz-content-sha256;x-amz-date'
  const canonical=[method,path,'','host:u3.altare.global','x-amz-content-sha256:'+hash,
    'x-amz-date:'+date,'',names,hash].join('\n')
  const key=scope.split('/').reduce(mac,utf8ToBytes('AWS4'+cfg.secret))
  const sig=bytesToHex(mac(key,['AWS4-HMAC-SHA256',date,scope,digest(canonical)].join('\n')))
  const headers={'x-amz-date':date,'x-amz-content-sha256':hash,
    authorization:'AWS4-HMAC-SHA256 Credential='+cfg.id+'/'+scope+', SignedHeaders='+names+', Signature='+sig}
  const res=await fetch('https://u3.altare.global'+path,{method,headers,body,redirect:'error'})
  if(!res.ok)throw Error('U3 '+res.status)
  return res.text()
}

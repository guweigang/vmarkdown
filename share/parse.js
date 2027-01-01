import {hostSnapshot} from './host-snapshot.mjs'
export {picture} from './picture.mjs'

// Each upload gets its own heap. Termination releases V's entire arena on
// success, abort, timeout and errors, even if the parser never returns.
export async function snapshot(file,image,{files=[],overrides,signal}={}){
  const {raw,unresolved}=await new Promise((resolve,reject)=>{
    const worker=new Worker('/host-v2.js',{type:'module'})
    const finish=(error,value)=>{
      worker.terminate()
      clearTimeout(timer)
      signal?.removeEventListener('abort',abort)
      if(error)reject(error)
      else resolve(value)
    }
    const abort=()=>finish(new DOMException('已取消','AbortError'))
    const timer=setTimeout(()=>finish(Error('解析超时，请重试或使用 Mac 分享。')),30000)
    if(signal?.aborted)return abort()
    signal?.addEventListener('abort',abort,{once:true})
    worker.onerror=()=>finish(Error('无法加载本地解析器，请重试或使用 Mac 分享。'))
    worker.onmessage=({data})=>finish(data.error?Error(data.error):null,data)
    try {worker.postMessage({file,files,overrides})} catch(e){finish(e)}
  })
  const result=await hostSnapshot(raw,image)
  signal?.throwIfAborted()
  if(new Blob([JSON.stringify(result.doc)]).size>700000)throw Error('预览超过 700 KB，请减少图片后重试')
  return {...result,unresolved}
}

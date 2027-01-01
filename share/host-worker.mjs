import {project} from './worker-core.mjs'
self.onmessage=async ({data:{file,files,overrides}})=>{
  try { self.postMessage(await project(file,files,overrides)) }
  catch(e){ self.postMessage({error:e.message||'文稿解析失败'}) }
}

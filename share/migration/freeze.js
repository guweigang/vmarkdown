// Temporary read-only gate while the D1 export and origin switch are verified.
import legacy from '../edge.js'
import proxy from '../proxy.js'
export default {
  async fetch(request,env,ctx) {
    const url=new URL(request.url)
    if(url.pathname!=='/api'||request.method!=='POST')return legacy.fetch(request,env,ctx)
    if(Number(request.headers.get('content-length'))>750000)return new Response(null,{status:413})
    let op
    try{op=(await request.clone().json()).op}catch{return new Response(null,{status:400})}
    if(!['read','check','status','list','threads','pull'].includes(op))
      return Response.json({error:503},{status:503,headers:{'Retry-After':'30','Cache-Control':'no-store','X-MDX-Mode':'readonly'}})
    const probe=await fetch('https://markdocx.app/_share/host-v2.js',{redirect:'manual',cache:'no-store'})
    const live=probe.status===200&&(probe.headers.get('content-type')||'').includes('javascript')
    await probe.body?.cancel()
    return (live?proxy:legacy).fetch(request,env,ctx)
  }
}

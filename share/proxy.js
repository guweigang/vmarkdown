import hostScript from "./generated/host-v2.txt"
// The edge only validates the transport and forwards a fixed set of routes.
// Identity, sessions, permissions, PostgreSQL and U3 are handled at the origin.
export default {
  async fetch(request,env) {
    const url=new URL(request.url)
    const api=url.pathname==='/api'
    if(url.protocol!=='https:'||url.hostname!=='share.markdocx.app'||
       (api?request.method!=='POST':request.method!=='GET'||!['/','/client.js','/host-v2.js'].includes(url.pathname)))
      return new Response(null,{status:404})
    const headers=new Headers()
    if(api){
      if(request.headers.has('origin')&&request.headers.get('origin')!==url.origin)
        return new Response(null,{status:403})
      if(Number(request.headers.get('content-length'))>750000)return new Response(null,{status:413})
      for(const key of ['origin','authorization','x-markdocx','cookie'])
        if(request.headers.has(key))headers.set(key,request.headers.get(key))
      headers.set('content-type','application/json')
      headers.set('x-mdx-origin',env.BROKER)
    }
    const response=url.pathname==="/host-v2.js"?new Response(hostScript):await fetch('https://markdocx.app/_share'+(url.pathname==='/'?'':url.pathname),{
      method:request.method,headers,body:api?request.body:undefined,redirect:'manual',cache:'no-store'
    })
    const h=new Headers({'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff',
      'Referrer-Policy':'no-referrer','X-Robots-Tag':'noindex, nofollow',
      'Content-Type':(api?'application/json':url.pathname==='/'?'text/html':'text/javascript')+'; charset=utf-8',
      'Content-Security-Policy':url.pathname==='/host-v2.js'?"default-src 'none'; script-src 'self' 'wasm-unsafe-eval'":"default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; base-uri 'none'; frame-ancestors 'none'; form-action 'none'"})
    if(api&&response.headers.has('set-cookie'))h.set('set-cookie',response.headers.get('set-cookie'))
    return new Response(response.body,{status:response.status,headers:h})
  }
}

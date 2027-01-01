import {accountAPI} from './accounts.js'
import hostScript from './generated/host-v2.txt'
// Route only the three sharing endpoints to the existing Altare HTTPS listener.
export default {
  async fetch(request,env,ctx) {
    const url = new URL(request.url)
    const api = url.pathname === '/api'
    if (url.protocol !== 'https:' || (api ? request.method !== 'POST' :
      !['/', '/client.js', '/host-v2.js'].includes(url.pathname) || request.method !== 'GET'))
      return new Response('Not found', {status:404})
    if (api && request.headers.has('origin') && request.headers.get('origin') !== url.origin) return new Response(null,{status:403})
    if (api && Number(request.headers.get('content-length')) > 750000) return new Response(null,{status:413})
    const forward = async payload => fetch('https://markdocx.app/_share' + (url.pathname==='/'?'':url.pathname), {
      method:request.method, body:api?JSON.stringify(payload):undefined, redirect:'manual',
      headers:api?{'content-type':'application/json'}:{}, cache:'no-store'
    })
    if(api){
      try{
        const result=await accountAPI(request,env,ctx,forward)
        const headers=new Headers({'content-type':'application/json','cache-control':'private,no-store','x-content-type-options':'nosniff'})
        if(result.headers.has('set-cookie'))headers.set('set-cookie',result.headers.get('set-cookie'))
        return new Response(result.body,{status:result.status,headers})
      }catch{return Response.json({error:503},{status:503})}
    }
    const upstream=url.pathname==='/host-v2.js' ? new Response(hostScript) : await forward()
    return new Response(upstream.body,{status:upstream.status,headers:{
      'Content-Type':api?'application/json':url.pathname==='/'?'text/html; charset=utf-8':'text/javascript; charset=utf-8',
      'Content-Security-Policy':url.pathname==='/host-v2.js'?"default-src 'none'; script-src 'self' 'wasm-unsafe-eval'":"default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
      'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff',
      'Referrer-Policy':'no-referrer','X-Robots-Tag':'noindex, nofollow'
    }})
  }
}

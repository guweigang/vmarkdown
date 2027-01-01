// Run from share/ after the Mac format-conversion test. No external requests.
import {locate} from './discussion.js'
import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
import {readFileSync, mkdirSync, writeFileSync} from 'node:fs'
import {join} from 'node:path'
const root=process.argv[2], dir=join(root,'异地 交付')
const shots=process.argv[3]
mkdirSync(shots,{recursive:true})
const browser=await chromium.launch({executablePath:process.env.CHROME})
const page=await browser.newPage({viewport:{width:1280,height:930}})
const base='https://share.test/'
const api=[],threads=[]
let delay=false
let published,link,revoked=false
page.on('pageerror',e=>console.error(e.message))
page.on('console',m=>{if(m.type()==='error')console.error(m.text().slice(0,220))})
page.setDefaultTimeout(12000)
await page.route('**/*',async route=>{
 const req=route.request(), path=req.url().slice(base.length)
 if(!req.url().startsWith(base))return route.abort()
 if(delay && path==='host-v2.js')await new Promise(r=>setTimeout(r,800))
 if(['','client.js','host-v2.js'].includes(path))return route.fulfill({
  path:path||'index.html',headers:{'Content-Security-Policy':path==='host-v2.js'
  ?"default-src 'none'; script-src 'self' 'wasm-unsafe-eval'"
  :"default-src 'none'; script-src 'self'; worker-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; img-src data:"}})
 if(path!=='api')return route.abort()
 const data=req.postDataJSON()
 api.push(data.op)
 const reply=json=>route.fulfill({json})
 if(data.op==='list')return reply({account:'测试',rows:link?[{id:link,revision:1,revoked,title:'采购报告',expires:Date.now()+86400000,review:true}]:[]})
 if(data.op==='revoke' && data.id===link){revoked=true;return reply({ok:true})}
 if(revoked)return route.fulfill({status:410,json:{}})
 if(data.op==='create'){published=data.doc;link=data.id;return reply({expires:Date.now()+86400000})}
 if(data.op==='threads')return reply({account:'测试',threads,owner:true})
 if(data.op==='resolve'){
   threads.find(t=>t.id===data.parent).resolved=data.closed?'测试':''
   return reply({ok:true})
 }
 if(data.op==='post'){
  const msg={id:(threads.length+1).toString().padStart(64,'0'),text:data.text,created:Date.now()/1000,author:'测试'}
  if(data.parent)threads.find(t=>t.id===data.parent).replies.push(msg)
  else threads.push({...msg,...JSON.parse(locate(published,data.anchor)),version:1,replies:[]})
  return reply({id:msg.id})
 }
 return reply({doc:published,review:true,expires:Date.now()+86400000})
})
try{
 await page.goto(base)
 delay=true
 const picker=page.locator('input[accept=".md,.mdocx"]')
 await picker.setInputFiles(join(dir,'mixed.md'))
 await page.getByText('停止',{exact:true}).click()
 delay=false
 await picker.setInputFiles({name:'损坏.mdocx',mimeType:'application/zip',buffer:Buffer.from('bad')})
 await page.locator('[role=alert]').first().waitFor()
 assert.equal(await page.locator('article').count(),0)
 assert(!api.includes('create'))
 console.log('PASS cancel and corrupt file')
 for(const [file,ref] of [['draft.md','host'],['采购报告.mdocx','host'],['mixed.md','mixed']]){
  await page.goto(base)
  const start=api.length
  await page.locator('input[accept=".md,.mdocx"]').setInputFiles(join(dir,file))
  await page.locator('article h1').first().waitFor()
  if(file.endsWith('.md')){
   assert.equal(await page.locator('article img').count(),0)
   await page.locator('input[accept="image/*"][multiple]').setInputFiles(join(root,'报价 图.png'))
  }
  await page.waitForFunction(()=>document.querySelectorAll('article img').length===2 &&
    [...document.querySelectorAll('article img')].every(i=>i.naturalWidth>0))
  assert(api.slice(start).every(op=>op==='list'))
  await page.getByRole('switch').click()
  await page.screenshot({path:join(shots,file+'.png'),fullPage:true})
  published=null
  await page.getByText('创建分享链接',{exact:true}).click()
  await page.getByText('复制链接',{exact:true}).first().waitFor()
  const mac=JSON.parse(readFileSync(join(dir,ref+'.json')))
  const blocks=published.blocks.map(([k,v])=>[k,k==='img'?'img':v])
  assert.deepEqual(blocks,mac.blocks.map(b=>[b.kind,b.kind==='img'?'img':b.rows??b.text]))
  assert.equal(published.blocks.filter(b=>b[0]==='img')[0][1],published.blocks.filter(b=>b[0]==='img')[1][1])
  assert.doesNotMatch(JSON.stringify(blocks),/SECRET|vmd-styles|请确认交付地点|报价%20图/)
  console.log('PASS',file,blocks.length)
 }
 await page.goto(base+'#'+link)
 await page.locator('article pre').waitFor()
 for(const [selector,word] of [['article td:nth-child(2)','200'],['article pre','示例'],['article p:last-child','30 日']]){
  const field=selector.includes('last-child')?page.locator('article p').last():page.locator(selector).first()
  await field.scrollIntoViewIfNeeded()
  const coordinate=await field.evaluate((el,word)=>{
   const start=el.textContent.indexOf(word)
   getSelection().setBaseAndExtent(el.firstChild,start,el.firstChild,start+word.length)
   return el.dataset.field
  },word)
  await page.locator('.annotate').click()
  await page.locator('textarea').fill('请核对'+word)
  await page.getByText('发送',{exact:true}).click()
  await field.locator('mark').waitFor()
  assert.equal(await field.locator('mark').innerText(),word)
  const t=threads.at(-1)
  assert.equal([t.block,t.row,t.col].join(','),coordinate)
  assert.equal(t.quote,word)
  await page.locator('.excerpt').filter({hasText:word}).click()
  await field.locator('mark.active').waitFor()
  console.log('PASS anchor',coordinate,word)
 }
 const card=page.locator('.thread').filter({hasText:'请核对200'})
 await card.getByText('回复',{exact:true}).click()
 await page.locator('textarea').fill('已核对单价')
 await page.getByText('发送',{exact:true}).click()
 await card.getByText('已核对单价').waitFor()
 await card.getByText('解决讨论').click()
 await card.getByText('重新打开').waitFor()
 await card.getByText('重新打开').click()
 await card.getByText('回复',{exact:true}).waitFor()
 console.log('PASS reply, resolve and reopen')
 await page.evaluate(()=>scrollTo({top:0,behavior:'instant'}))
 await page.screenshot({path:join(shots,'review.png'),fullPage:true})
 writeFileSync(join(shots,'anchors.json'),JSON.stringify(threads))
 await page.goto(base)
 await page.getByText('撤销',{exact:true}).click()
 await page.getByText('确认撤销',{exact:true}).click()
 await page.getByText('已撤销',{exact:true}).waitFor()
 assert(revoked)
 await page.goto(base+'#'+link)
 await page.getByText('此分享已失效').waitFor()
 assert.equal(await page.locator('article').count(),0)
 console.log('PASS revoke and stale link')
} catch(e){console.error((await page.locator('body').innerText()).slice(0,350));throw e}
finally {await browser.close()}

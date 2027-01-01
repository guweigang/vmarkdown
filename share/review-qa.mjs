import {chromium,devices} from 'playwright-core'
import assert from 'node:assert/strict'
import {mkdirSync} from 'node:fs'
import {randomBytes} from 'node:crypto'
const output='../dist/web-review'
mkdirSync(output,{recursive:true})
const base='https://share.markdocx.app/'
const browser=await chromium.launch({executablePath:process.env.CHROME})
const make=async mobile=>{
 const p=await browser.newPage(mobile?devices['iPhone 13']:{})
 if(process.env.PREVIEW){
  await p.route(base,r=>r.fulfill({path:'index.html'}))
  await p.route(base+'client.js',r=>r.fulfill({path:'client.js'}))
 }
 p.setDefaultTimeout(24000)
 p.on('pageerror',e=>console.log('browser',e.message.slice(0,100)))
 p.on('response',r=>{if(r.url().endsWith('/api'))console.log(r.request().postDataJSON().op,r.status())})
 p.on('dialog',d=>d.accept())
 const c=await p.context().newCDPSession(p)
 await c.send('WebAuthn.enable')
 await c.send('WebAuthn.addVirtualAuthenticator',{options:{protocol:'ctap2',transport:'internal',hasResidentKey:true,hasUserVerification:true,isUserVerified:true,automaticPresenceSimulation:true}})
 await p.goto(base)
 if(!mobile){await p.getByText('创建账号',{exact:true}).waitFor();await p.screenshot({path:output+'/login.png'})}
 await p.getByText('创建账号',{exact:true}).click()
 await p.getByPlaceholder('用户名',{exact:true}).fill('qa_'+randomBytes(10).toString('hex'))
 await p.getByText('创建通行密钥',{exact:true}).click()
 await p.getByText('已安全保存，继续',{exact:true}).click()
 await p.getByText('选择文稿…').waitFor()
 return p
}
const post=(p,args)=>p.evaluate(async args=>{
 const r=await fetch('/api',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(args)})
 return [r.status,await r.json()]
},args)
// Use the protected test receipt from the QA environment. Never log credentials.
let {LINK:id,CODE:code}=process.env
const click=(p,t)=>p.getByText(t,{exact:true}).first().click()
async function open(p){
 await p.goto(base+'#'+id)
 await p.locator('input[type=password]').fill(code)
 await click(p,'打开文稿')
 await p.locator('article').waitFor()
 await p.locator('.review.enabled').waitFor()
}
async function annotate(p,selector,quote,text){
 const el=p.locator(selector).filter({hasText:quote}).first()
 await el.scrollIntoViewIfNeeded()
 await el.evaluate((el,q)=>{
  const n=el.firstChild,i=n.textContent.indexOf(q)
  const r=new Range();r.setStart(n,i);r.setEnd(n,i+q.length)
  getSelection().removeAllRanges();getSelection().addRange(r)
 },quote)
 await click(p,'添加批注')
 await send(p,text)
}
async function send(p,text){
 await p.locator('textarea').fill(text)
 await click(p,'发送')
 await p.getByText(text,{exact:true}).first().waitFor()
}
let owner,account
try{
 const a=await make(false),b=await make(true)
 if(!id){
   owner=await make(false)
   account=(await post(owner,{op:'status'}))[1].account
   await owner.locator('input[accept=".md,.mdocx"]').setInputFiles('purchase.md')
   await owner.getByRole('switch').click()
   await owner.getByRole('switch',{checked:true}).waitFor()
   await owner.waitForTimeout(250)
   await owner.screenshot({path:output+'/publish.png'})
   await click(owner,'创建分享链接')
   id=(await owner.locator('a.link').getAttribute('href')).split('#')[1]
   code=await owner.locator('div.link').textContent()
 }
 await open(a)
 assert.equal((await post(a,{op:'pull',id}))[0],403)
 assert.equal((await post(b,{op:'threads',id,code:''}))[0],401)
 const guest=await browser.newPage()
 await guest.goto(base)
 assert.equal((await post(guest,{op:'threads',id,code}))[0],403)
 await annotate(a,'td','1,200','请核对纸箱含税金额。')
 await a.locator('.excerpt').first().click()
 await a.locator('mark.active').first().click()
 await a.locator('.thread.active').waitFor()
 await open(b)
 await b.locator('mark').first().tap()
 await click(b,'回复')
 await send(b,'已核对，10 箱 × 120 元。')
 await click(b,'关闭')
 await annotate(b,'article p','30 日内','付款期限从收到发票开始吗？')
 await b.locator('.excerpt').last().tap()
 assert(await b.locator('.discussion').isHidden())
 await b.locator('mark.active').tap()
 assert(await b.evaluate(()=>document.querySelector('mark.active').getBoundingClientRect().bottom<document.querySelector('.discussion').getBoundingClientRect().top))
 await click(a,'刷新')
 await a.getByText('付款期限从收到发票开始吗？').waitFor()
 await a.evaluate(()=>window.scrollTo(0,0))
 for(const [p,name] of [[a,'desktop'],[b,'phone']]){
  assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
  for(const theme of ['浅色','深色','跟随系统']){
   await p.getByRole('button',{name:'阅读外观'}).click()
   await p.getByRole('menuitemradio',{name:theme,exact:true}).click()
   await p.waitForTimeout(300)
   if(theme==='跟随系统')continue
   assert.equal(await p.locator('html').evaluate(el=>el.classList.contains('dark')),theme==='深色')
   await p.screenshot({path:output+'/'+name+(theme==='深色'?'-dark':'-light')+'.png'})
  }
 }
 const [,data]=await post(a,{op:'threads',id,code})
 const last=data.threads.at(-1)
 assert.notEqual(data.threads[0].author,last.author)
 const req={op:'post',expected:data.account,id,code,request:randomBytes(32).toString('hex'),parent:last.id,text:'以验收和收票均完成为准。'}
 const r=await post(a,req)
 assert.equal(r[0],200)
 assert.deepEqual(await post(a,req),r)
 assert.equal((await post(a,{...req,parent:null,anchor:{...last,quote:'假'}}))[0],400)
 await b.reload()
 await b.locator('input[type=password]').fill(code)
 await click(b,'打开文稿')
 await b.locator('.review button').click()
 await b.getByText(req.text).waitFor()
 console.log('PASS desktop/mobile, scoped access, anchors, two-way navigation, replies, retry and reopen')
 const decision={op:'resolve',id,code,closed:true,version:0,count:1,parent:last.id,expected:account}
 assert.equal((await post(a,{...decision,expected:data.account}))[0],403)
 if(process.env.WAIT_MAC){
   console.log('Waiting for Mac response')
   await b.getByText('Mac 审核通过，请按报价执行。').waitFor({timeout:420000})
   await b.getByText(/已解决 ·/).waitFor({timeout:240000})
   await b.screenshot({path:output+'/mobile-resolved.png'})
   await a.getByText(/已解决 ·/).waitFor({timeout:60000})
   await a.screenshot({path:output+'/browser-resolved.png'})
   console.log('PASS Mac reply and resolution seen on both clients')
 }
 if(owner){
   assert.equal((await post(owner,{...decision,count:0}))[0],409)
   assert.equal((await post(owner,decision))[0],200)
   assert.equal((await post(owner,decision))[0],409)
   await click(b,'刷新')
   await b.getByText(/已解决 ·/).waitFor()
   for(const status of ['已解决','待处理','全部']){
     await b.locator('.reviewFilters').getByText(status,{exact:true}).tap()
     assert.equal(await b.locator('.thread:visible').count(),status==='全部'?2:1)
   }
   assert.equal((await post(a,{...req,request:randomBytes(32).toString('hex')}))[0],409)
   assert.equal((await post(owner,{...decision,closed:false,version:1}))[0],200)
   assert.equal((await post(a,{op:'threads',id,code}))[1].threads.at(-1).resolved,'')
   console.log('PASS stale close, owner only, resolved, locked reply, reopen')
   assert.equal((await post(owner,{op:'update',id,code,days:1,review:false,revision:1,expected:account}))[0],200)
   assert.equal((await post(b,{op:'threads',id,code}))[0],403)
   assert.equal((await post(owner,{op:'pull',id}))[1].threads.length,2)
   console.log('PASS disabled review and owner history')
 }
}finally{
 if(owner&&id){
   const row=(await post(owner,{op:'list'}))[1].rows.find(r=>r.id===id)
   assert.equal((await post(owner,{op:'revoke',id,revision:row.revision,expected:account}))[0],200)
   assert.equal((await post(owner,{op:'read',id,code}))[0],410)
   console.log('PASS revoke')
 }
 await browser.close()
}

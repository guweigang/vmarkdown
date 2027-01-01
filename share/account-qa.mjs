import {chromium,devices} from 'playwright-core'
import assert from 'node:assert/strict'
import {createHash,randomBytes} from 'node:crypto'
import {mkdirSync} from 'node:fs'
mkdirSync('../dist/web-review',{recursive:true})
const base='https://share.markdocx.app/'
const browser=await chromium.launch({executablePath:process.env.CHROME})
async function preview(p){
 if(process.env.PREVIEW){
  await p.route(base,r=>r.fulfill({path:'index.html'}))
  await p.route(base+'client.js',r=>r.fulfill({path:'client.js'}))
 }
}
const make=async mobile=>{
 const p=await browser.newPage(mobile?devices['iPhone 13']:{})
 await preview(p)
 p.setDefaultTimeout(25000)
 p.on('pageerror',e=>console.log('browser',e.message.slice(0,100)))
 p.on('response',r=>{if(r.url().endsWith('/api'))console.log(r.request().postDataJSON().op,r.status())})
 p.on('dialog',d=>d.accept())
 const c=await p.context().newCDPSession(p)
 await c.send('WebAuthn.enable')
 await c.send('WebAuthn.addVirtualAuthenticator',{options:{protocol:'ctap2',transport:'internal',hasResidentKey:true,hasUserVerification:true,isUserVerified:true,automaticPresenceSimulation:true}})
 await p.goto(base)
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
try{
 const a=await make(false),b=await make(true)
 await a.getByText('退出',{exact:true}).click()
 await a.getByText('使用通行密钥登录').click()
 await a.getByText('选择文稿…').waitFor()
 await a.locator('input[accept=".md,.mdocx"]').setInputFiles('purchase.md')
 await a.getByText('创建分享链接').click()
 const url=await a.locator('a.link').getAttribute('href')
 const code=await a.locator('div.link').textContent()
 const id=url.split('#')[1]
 const [,mine]=await post(a,{op:'list'}),[,other]=await post(b,{op:'list'})
 assert.equal(mine.rows.length,1)
 assert.equal(other.rows.length,0)
 assert.equal((await post(b,{op:'revoke',id,revision:1,expected:other.account}))[0],403)
 const p=await browser.newPage(devices['iPhone 13'])
 await preview(p)
 await p.goto(url)
 await p.locator('input').fill(code)
 await p.getByText('打开文稿').tap()
 await p.locator('article table').waitFor({timeout:15000})
 assert((await p.locator('article').innerText()).includes('1,300'))
 await a.getByText('管理链接',{exact:true}).click()
 await a.getByText('权限',{exact:true}).waitFor()
 await a.screenshot({path:'../dist/web-review/manage.png'})
 await a.getByText('权限',{exact:true}).click()
 await a.getByRole('combobox',{name:'有效期'}).click()
 await a.getByRole('option',{name:'30 天'}).click()
 await a.getByRole('switch').click()
 await a.waitForTimeout(300)
 await a.screenshot({path:'../dist/web-review/permissions.png'})
 await a.getByText('保存权限').click()
 const next=await a.locator('div.link').textContent()
 assert.notEqual(code,next)
 assert.equal((await post(a,{op:'check',id,code}))[0],401)
 assert.equal((await post(a,{op:'check',id,code:next}))[0],200)
 const verifier=randomBytes(32).toString('hex')
 const challenge=createHash('sha256').update(verifier).digest('hex')
 const mac=data=>p.request.post(base+'api',{headers:{'X-MarkDocX':'mac'},data})
 assert.equal((await mac({op:'pair',challenge})).status(),200)
 await a.goto(base+'#mac-'+challenge)
 await a.getByText('确认登录这台 Mac').click()
 await a.getByText(/已授权/).waitFor()
 const claim=await mac({op:'claim',verifier})
 assert.equal((await claim.json()).account,mine.account)
 assert.equal((await mac({op:'claim',verifier})).status(),410)
 await a.goto(base)
 await a.getByText('撤销',{exact:true}).click()
 await a.getByText('确认撤销',{exact:true}).click()
 await a.getByText('已撤销',{exact:true}).waitFor()
 await p.reload()
 await p.getByText('此分享已失效').waitFor()
 console.log('PASS')
}finally{await browser.close()}

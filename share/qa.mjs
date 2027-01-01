import {createHash} from 'node:crypto'
import {chromium,devices} from 'playwright-core'
import {homedir} from 'node:os'
import {zipSync,strToU8} from 'fflate'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const base='https://share.markdocx.app/'
const browser=await chromium.launch({executablePath:process.env.CHROME,headless:true})
const page=async mobile=>{
 const p=await browser.newPage(mobile?devices['iPhone 13']:{viewport:{width:1280,height:920}})
 p.setDefaultTimeout(18000)
 p.on('pageerror',e=>console.log('error',e.message))
 p.on('dialog',d=>d.accept())
 return p
}
try {
 const author=await page(process.argv.includes('--mobile-author'))
 await author.goto(base)
 const upload=async file=>author.locator('input[type=file]').setInputFiles(file)
 await author.getByText('迁移旧版管理账号').click()
 await upload(homedir()+'/Library/Application Support/MarkDocX/Share.owner')
 await author.getByText('选择文稿…').waitFor()
 const demo=process.argv.includes('--demo')
 const name='采购报告 QA '+Date.now()
 const doc=readFileSync('../desktop/tests/purchase-report-office.md','utf8').replace('# 采购报告','# '+name)
 const parts={'document.md':strToU8(doc),'reviews.json':strToU8('private-review'),'macros.json':strToU8('private-macro'),'layout.json':strToU8('{}')}
 const hashes=Object.fromEntries(Object.entries(parts).map(([k,v])=>[k,createHash('sha256').update(v).digest('hex')]))
 const file=zipSync({...parts,'manifest.json':strToU8(JSON.stringify({format:'MarkDocX',version:1,hashes}))})
 await upload(demo?'purchase.md':{name:'purchase.mdocx',mimeType:'application/zip',buffer:Buffer.from(file)})
 await author.locator('article table').waitFor()
 if(demo){await author.getByLabel('访问权限').click();await author.getByRole('option',{name:'持链接可查看'}).click()}
 await author.getByText('创建分享链接').click()
 if(demo)await author.getByText('确认公开').click()
 await author.locator('a.link').waitFor()
 const url=await author.locator('a.link').getAttribute('href')
 if(demo)console.log(url)
 const code=demo?'':await author.locator('div.link').textContent()
 const pages=[]
 for(const mobile of [false,true]){
   const p=await page(mobile);pages.push(p)
   await p.goto(url)
   if(!demo){
     await p.locator('input').fill(code)
     await p.getByText('打开文稿').click()
   }
   await p.locator('article table').waitFor()
   assert((await p.locator('article table').innerText()).replaceAll(',','').includes('1300'))
   assert(!await p.evaluate(()=>document.documentElement.scrollWidth>innerWidth))
   if(demo)await p.screenshot({path:'/tmp/mdx-share-'+(mobile?'phone':'desktop')+'.png',fullPage:true})
   if(mobile)await p.locator('#toc').tap()
   else await p.locator('#toc').click()
   await p.locator('aside button').filter({hasText:'供应商报价'}).click()
   console.log(mobile?'phone':'desktop','read and navigation passed')
 }
 if(!demo){
   await author.getByText('管理链接').click()
   const row=author.locator('b').filter({hasText:name}).locator('..').locator('..').locator('nav')
   await row.getByText('权限',{exact:true}).click()
   await author.getByText('保存权限').click()
   await author.locator('div.link').waitFor()
   const newCode=await author.locator('div.link').textContent()
   assert.notEqual(newCode,code)
   await Promise.all(pages.map(async p=>{
     await p.getByText('需要访问码').waitFor({timeout:35000})
     await p.locator('input').fill(newCode)
     await p.getByText('打开文稿').click()
     await p.locator('article table').waitFor()
   }))
   console.log('rotation passed')
   await author.getByText('管理链接').click()
   await row.getByText('撤销',{exact:true}).click()
   await author.getByText('确认撤销').click()
   await Promise.all(pages.map(p=>p.getByText('此分享已失效').waitFor({timeout:35000})))
   console.log('live revoke passed')
   await author.getByText('已撤销',{exact:true}).first().waitFor()
   for(const p of pages){await p.reload();await p.getByText('此分享已失效').waitFor()}
   console.log('revoked')
 }
}finally{await browser.close()}

import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
import {resolve} from 'node:path'
const browser=await chromium.launch({executablePath:process.env.CHROME})
try{
 const p=await browser.newPage({permissions:['clipboard-write','clipboard-read']})
 const url=process.argv[2]
 if(process.argv.includes('--preview')){
   for(const [path,file] of [['/','index.html'],['/client.js','client.js']])
     await p.route(new URL(path,url).href,route=>route.fulfill({path:resolve(file)}))
 }
 await p.goto(url)
 await p.locator('article').waitFor({timeout:12000})
 const button=name=>p.getByRole('button',{name,exact:true})
 for(const width of [835,390,320,820,1280]){
   await p.setViewportSize({width,height:720})
   const aside=p.locator('aside')
   await aside.waitFor({state:'hidden'})
   if(width>=820){
     await button('插入表格').click()
     await p.getByText('只读快照',{exact:true}).waitFor()
     await p.keyboard.press('Escape')
   }
   await button('目录').click()
   await aside.getByText('二、验收标准').click()
   assert.equal(await aside.isVisible(),width>800)
   if(width>800)await button('目录').click()
   const font=()=>p.locator('article').evaluate(a=>parseFloat(getComputedStyle(a).fontSize))
   const size=await font()
   await p.getByLabel('缩放').selectOption('125')
   assert(await font()>size)
   await p.getByLabel('缩放').selectOption('100')
   await button('分享').click()
   assert.equal(await font(),size)
   await p.getByRole('menuitem',{name:'复制链接'}).click()
   assert.equal(await p.evaluate(()=>navigator.clipboard.readText()),url)
   assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth&&document.querySelector('header').getBoundingClientRect().top===0&&document.querySelector('h2:nth-of-type(2)').getBoundingClientRect().top>=document.querySelector('header').offsetHeight))
   await p.evaluate(()=>{scrollTo(0,0);document.activeElement.blur()});await p.mouse.move(0,0);await p.keyboard.press('Escape');await p.mouse.click(2,2);await p.waitForFunction(()=>scrollY===0)
   console.log(width,'ok')
   await p.screenshot({path:'/tmp/mdx-bar-'+width+'.png',clip:{x:0,y:0,width,height:185}})
 }
 await p.emulateMedia({media:'print'})
 assert(!await p.locator('header').isVisible())
 assert(await p.locator('article').isVisible())
}finally{await browser.close()}

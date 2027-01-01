import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { chromium } from 'playwright-core'
import { hostSnapshot } from './host-snapshot.mjs'
const root = process.argv[2]
const { doc } = await hostSnapshot(readFileSync(root+'/risk.json'))
const expected = doc.blocks.filter(([kind])=>kind==='blockquote').map(([,s])=>s)
assert.equal(expected.length,2)
const browser=await chromium.launch({executablePath:process.env.CHROME})
try {
  for (const [width,colorScheme] of [[1140,'light'],[390,'dark'],[320,'light']]) {
    const page=await browser.newPage({viewport:{width,height:900},colorScheme})
    page.setDefaultTimeout(5000)
    await page.route('**/*',route=>{
      const req=route.request(), path=new URL(req.url()).pathname
      if (path==='/read'||path==='/client.js') return route.fulfill({path:root+'/share/'+(path==='/read'?'index.html':'client.js')})
      if(path==='/api' && req.postDataJSON()?.op==='read')return route.fulfill({json:{doc,review:false}})
      return route.fulfill({status:403,json:{}})
    })
    await page.goto('https://share.markdocx.app/read#'+'1'.repeat(64))
    const cards=page.locator('article blockquote[data-tone]')
    await cards.nth(1).waitFor()
    assert.deepEqual(await cards.allTextContents(),expected)
    assert.deepEqual(await cards.evaluateAll(nodes=>nodes.map(n=>n.dataset.tone)),['danger','warning'])
    assert.ok(await cards.evaluateAll(nodes=>nodes.every(n=>n.scrollWidth<=n.clientWidth+1)))
    await page.screenshot({path:root+'/web-'+width+'.png',fullPage:true})
    console.log('PASS',width,colorScheme)
    await page.close()
  }
} finally { await browser.close() }

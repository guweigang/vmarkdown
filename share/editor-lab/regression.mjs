import { chromium } from 'playwright-core'
import { createServer } from 'node:http'
import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
const dir = '../../dist/cloud-editor/'
const server = createServer((req, res) => {
  const path = req.url === '/' ? 'index.html' : req.url.slice(1)
  if (!['editor.js', 'index.html', 'projection.js'].includes(path))
    return res.writeHead(404).end()
  res.setHeader(
    'Content-Type',
    path.endsWith('js') ? 'text/javascript' : 'text/html',
  )
  res.end(readFileSync(dir + path))
})
await new Promise((r) => server.listen(0, '127.0.0.1', r))
const browser = await chromium.launch({ executablePath: process.env.CHROME })
try {
  const url =
    process.env.PREVIEW_URL || 'http://127.0.0.1:' + server.address().port + '/'
  const p = await browser.newPage({
    viewport: { width: 1360, height: 900 },
    locale: 'zh-CN',
  })
  const errors = []
  p.on('pageerror', (e) => {
    errors.push(e.message)
    console.log(e.message.slice(0, 260))
  })
  p.on('console', (m) => {
    if (m.type() === 'error') console.log(m.text().slice(0, 180))
  })
  p.setDefaultTimeout(6000)
  await p.goto(url)
  const root = process.env.PREVIEW_URL ? p.frameLocator('iframe').first() : p
  await p.waitForTimeout(850)
  await p.screenshot({ path: dir + 'desktop.png' })
  console.log(
    await root
      .locator('body')
      .innerText()
      .then((s) => s.slice(0, 135)),
  )
  await root.locator('[data-ready=true]').waitFor()
  assert.equal(await root.locator('table tr').count(), 4)
  assert.equal(await root.locator('aside button').count(), 4)
  // cases
  const button = (name) => root.getByRole('button', { name, exact: true })
  const menu = (name) => root.getByRole('menuitem', { name, exact: true })
  const toggle = async (name) => {
    await button('文稿模式').click()
    await menu(name).click()
    await p.waitForTimeout(350)
  }
  const key = process.platform === 'darwin' ? 'Meta' : 'Control'
  const ready = async () => {
    await p.waitForTimeout(500)
    await root.getByRole('status').filter({ hasText: '已存到本机' }).waitFor()
  }
  const line = root
    .locator('.cm-line')
    .filter({ hasText: '本次计划采购' })
    .first()
  const cell = root.locator('tbody tr:nth-child(2) td:nth-child(3)')
  const exportText = async () => {
    await button('文稿操作').click()
    const done = p.waitForEvent('download')
    await menu('下载 Markdown 副本').click()
    return readFileSync(await (await done).path(), 'utf8')
  }
  const original = readFileSync('../purchase.md', 'utf8')
  const baseline = await exportText()
  assert.equal(baseline, original)
  await line.click()
  await p.keyboard.press(key + '+ArrowLeft')
  await p.keyboard.insertText('追加📦中文')
  await ready()
  assert.ok((await exportText()).includes('追加📦中文'))
  await button('撤销').click()
  await ready()
  assert.equal(await exportText(), original)
  await button('重做').click()
  await ready()
  await p.reload()
  await root.locator('[data-ready=true]').waitFor()
  assert.ok((await line.innerText()).includes('追加📦中文'))
  console.log('PASS 中文、emoji、撤销重做、刷新恢复')
  await cell.click()
  const field = cell.locator('input')
  await field.fill('128')
  await field.press('Enter')
  await ready()
  assert.equal(await cell.innerText(), '128')
  const changed = await exportText()
  assert.ok(changed.includes('| 纸箱 | 10 | 128 | 1,200 |'))
  await cell.click()
  await field.fill('123')
  await field.press('Escape')
  assert.equal(await exportText(), changed)
  await button('撤销').click()
  await ready()
  assert.equal(await cell.innerText(), '120')
  await button('重做').click()
  await ready()
  assert.equal(await exportText(), changed)
  console.log('PASS 表格就地编辑、取消、撤销与导出')
  await toggle('阅读')
  assert.equal(
    await root.locator('.cm-content').getAttribute('contenteditable'),
    'false',
  )
  assert.equal(await root.locator('td[tabindex]').count(), 0)
  await toggle('源码')
  assert.equal(await root.locator('table').count(), 0)
  assert.ok(
    (await root.locator('.cm-content').innerText()).includes(
      '## 一、供应商报价',
    ),
  )
  await toggle('编辑')
  await root.locator('table').waitFor()
  await line.click()
  await line.evaluate((el) => {
    const t = el.firstChild
    const start = t.data.indexOf('计划采购')
    const r = document.createRange()
    r.setStart(t, start)
    r.setEnd(t, start + 4)
    const s = window.getSelection()
    s.removeAllRanges()
    s.addRange(r)
  })
  await p.waitForTimeout(140)
  await button('加粗').click()
  await ready()
  assert.ok((await exportText()).includes('**计划采购**'))
  assert.equal(await root.locator('.md-strong').innerText(), '计划采购')
  await button('撤销').click()
  await ready()
  assert.equal(await exportText(), changed)
  console.log('PASS 切换阅读和源码、行内格式与撤销')
  p.on('dialog', (d) => d.accept())
  await button('文稿操作').click()
  await menu('恢复示例').click()
  await ready()
  assert.equal(await exportText(), original)
  await root.locator('aside button').last().click()
  await p.waitForTimeout(250)
  assert.ok(
    await root
      .locator('.md-h2')
      .last()
      .evaluate((e) => e.getBoundingClientRect().bottom < innerHeight),
  )
  await root.locator('aside button').first().click()
  await p.waitForTimeout(400)
  await button('文稿目录').click()
  await root.locator('body').evaluate(() => window.scrollTo(0, 0))
  for (const width of [390, 320, 768, 1100]) {
    await p.setViewportSize({ width, height: 850 })
    await p.waitForTimeout(300)
    assert.ok(
      await root
        .locator('body')
        .evaluate((e) => e.scrollWidth <= innerWidth + 1),
      'overflow ' + width,
    )
    if (width === 390) await p.screenshot({ path: dir + 'mobile.png' })
  }
  await p.emulateMedia({ colorScheme: 'dark' })
  await p.waitForTimeout(400)
  assert.ok(
    await root.locator('html').evaluate((el) => el.classList.contains('dark')),
  )
  await p.screenshot({ path: dir + 'dark.png' })
  console.log('PASS 重置、目录、手机宽度、深色')
  assert.deepEqual(errors, [])
} finally {
  await browser.close()
  server.close()
}

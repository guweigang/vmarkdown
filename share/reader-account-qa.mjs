import { chromium } from 'playwright-core'
import assert from 'node:assert/strict'
import { readFileSync, mkdirSync } from 'node:fs'
const out = '../dist/web-review'
mkdirSync(out, { recursive: true })
const browser = await chromium.launch({ executablePath: process.env.CHROME })
const logo = readFileSync('../assets/markdocx-128.png').toString('base64')
const url = process.argv[2]
try {
  const p = await browser.newPage()
  p.setDefaultTimeout(18000)
  if (process.argv.includes('--preview')) {
    for (const [path, file] of [
      ['/read', 'index.html'],
      ['/client.js', 'client.js'],
    ])
      await p.route(new URL(path, url).href, (r) => r.fulfill({ path: file }))
  }
  await p.goto(url)
  const avatar = p.locator('header .reader-account')
  await avatar.waitFor()
  assert.equal(
    await p.locator('link[rel=icon]').getAttribute('href'),
    'data:image/png;base64,' + logo,
  )
  const screenshot = async (width, mode) => {
    await p.setViewportSize({ width, height: 750 })
    await p.waitForTimeout(350)
    const stats = await p.evaluate(() => {
      const a = document
        .querySelector('.reader-account')
        .getBoundingClientRect()
      return [
        a.right <= innerWidth,
        document.documentElement.scrollWidth <= innerWidth,
        document.querySelector('header b').offsetWidth,
      ]
    })
    console.log(width, mode, stats)
    assert(stats[0] && stats[1] && stats[2] >= 32)
    await p.screenshot({
      path: out + '/reader-' + mode + '-' + width + '.png',
      clip: { x: 0, y: 0, width, height: 135 },
    })
  }
  await avatar.click()
  await p.getByRole('menuitem', { name: '使用通行密钥登录' }).waitFor()
  await p.keyboard.press('Escape')
  for (const w of [1200, 820, 736, 541, 390, 320]) await screenshot(w, 'guest')
  // No real account data. Stub status/profile only; read actual published snapshot.
  let photo = false
  await p.route('**/api', (r) => {
    const op = r.request().postDataJSON().op
    if (op === 'status') return r.fulfill({ json: { account: 'qa' } })
    if (op === 'profile')
      return r.fulfill({
        json: {
          nickname: '测试用户',
          avatar: photo ? 'data:image/png;base64,' + logo : '',
        },
      })
    return r.continue()
  })
  await p.emulateMedia({ colorScheme: 'dark' })
  const sync = () =>
    p.evaluate(() => window.dispatchEvent(new Event('mdx-session')))
  await sync()
  await avatar.getByText('测', { exact: true }).waitFor()
  await screenshot(390, 'initial')
  photo = true
  await sync()
  await avatar.locator('img').waitFor()
  await screenshot(1200, 'photo')
  await avatar.click()
  await p.getByRole('menuitem', { name: '账号与我的分享' }).waitFor()
  await p.keyboard.press('Escape')
  await p.unroute('**/api')
  await sync()
  await p.getByRole('button', { name: /未登录/ }).waitFor()
  console.log('PASS')
} finally {
  await browser.close()
}

import { chromium } from 'playwright-core'
import assert from 'node:assert/strict'
const out = new URL('../../dist/home-v2/', import.meta.url)
const browser = await chromium.launch({ executablePath: process.env.CHROME })
try {
  for (const width of [1440, 390, 320, 768, 1024]) {
    const p = await browser.newPage({
      viewport: { width, height: width === 1440 ? 1020 : 850 },
      locale: 'zh-CN',
    })
    p.setDefaultTimeout(3000)
    p.on('pageerror', console.error)
    await p.goto(process.env.HOME_TEST_URL || new URL('index.html', out).href)
    if (width === 1440) await p.screenshot({ path: out.pathname + 'hero.png' })
    for (const en of [false, true]) {
      if (en && width === 1440) {
        await p.locator('.hero .actions button').click()
        await p.waitForTimeout(350)
        await p.screenshot({ path: out.pathname + 'review.png' })
        await p.keyboard.press('Escape')
        await p.waitForTimeout(250)

      }
      if (en) await p.getByText('EN', { exact: true }).click()
      for (const dark of [false, true]) {
        if (dark)
          await p.getByLabel(en ? 'Dark' : '深色', { exact: true }).click()
        await p.waitForTimeout(250)
        const phone = p.locator('.stage .phone')
        assert(
          await phone.evaluate((el) => {
            const screen = el
              .querySelector('.display-area')
              .getBoundingClientRect()
            const content = el
              .querySelector('.display-area img')
              .getBoundingClientRect()
            return (
              el.querySelector('.bezel').offsetWidth > 0 &&
              content.top > screen.top &&
              content.bottom < screen.bottom &&
              Math.abs(content.width / content.height - 1170 / 1992) < 0.005
            )
          }),
        )
        await p.locator('.hero .actions a').click()
        const panel = p.locator('.downloads')
        await panel.waitFor()
        assert.equal(await panel.locator('a').count(), 4)
        const links = await panel.locator('a').evaluateAll(items => items.map(a => a.href))
        assert.deepEqual(links.map(href => href.split('/').pop()), ['MarkDocX-0.6.0-macos-arm64-adhoc.dmg','MarkDocX-macos-x64.zip','v0.6.0','SHA256SUMS'])
        assert(await panel.evaluate(el => el.scrollWidth <= el.clientWidth))
        await p.keyboard.press('Escape')
        await panel.waitFor({state:'hidden'})
        if (width === 1440 && !en)
          await p
            .locator('.stage')
            .screenshot({
              path: out.pathname + (dark ? 'devices-dark' : 'devices') + '.png',
            })
        await p.evaluate(() => window.scrollTo(0, 0))
        await p.screenshot({
          path:
            out.pathname +
            width +
            '-' +
            (en ? 'en' : 'zh') +
            (dark ? '-dark' : '') +
            '.png',
          fullPage: width === 1440 && !en && !dark,
        })
        assert(
          await p.evaluate(
            () => document.documentElement.scrollWidth <= innerWidth,
          ),
        )
        if (dark)
          await p.getByLabel(en ? 'Light' : '浅色', { exact: true }).click()
      }
    }
    await p.reload()
    await p.locator('.stage .phone').click()
    await p.locator('.lightbox img').waitFor()
    await p.keyboard.press('Escape')
    await p.waitForSelector('html[lang=en]')
    if (width <= 900) {
      await p.getByLabel('Menu').click()
      await p.locator('nav a').first().click()
    }
    for (const b of await p.locator('.tabs button').all()) await b.click()
    await p.locator('.stage .doc').click()
    await p.keyboard.press('Escape')
    await p.locator('.hero .actions button').click()
    await p.waitForTimeout(300)
    await p.screenshot({ path: out.pathname + width + '-demo.png' })
    await p.locator('textarea').fill('Test')
    await p.locator('form button').click()
    await p.getByText('You · Test').waitFor()
    await p.getByText('Resolve', { exact: true }).click()
    await p.getByText('Reopen', { exact: true }).click()
    await p.locator('.quote').last().click()
    assert.equal(await p.getByText('You · Test').count(), 0)
    await p.locator('textarea').fill('Draft')
    await p.locator('.quote').first().click()
    await p.locator('.quote').last().click()
    assert.equal(await p.locator('textarea').inputValue(), 'Draft')
    await p.keyboard.press('Escape')
    console.log(width, 'PASS')
    await p.close()
  }
} finally {
  await browser.close()
}

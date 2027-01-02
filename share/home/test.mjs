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
        await p.locator('.home-link').click()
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
        const links = await panel
          .locator('a')
          .evaluateAll((items) => items.map((a) => a.href))
        const repo = 'https://github.com/guweigang/vmarkdown/releases'
        const assets = repo + '/download/v0.8.0/'
        assert.deepEqual(links, [
          assets + 'MarkDocX-0.8.0-macos-arm64-adhoc.dmg',
          assets + 'MarkDocX-macos-x64.zip',
          repo + '/tag/v0.8.0',
          assets + 'SHA256SUMS',
        ])
        assert(await panel.evaluate((el) => el.scrollWidth <= el.clientWidth))
        await p.keyboard.press('Escape')
        await panel.waitFor({ state: 'hidden' })
        if (width === 1440 && !en)
          await p.locator('.stage').screenshot({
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
    const play = p.locator('.play')
    const value = () => play.locator('[data-total]').innerText()
    const qty = play.locator('tbody input').nth(1)
    const chart = play.locator('[data-chart]')
    await chart.locator('svg').first().waitFor()
    assert.equal(await value(), '1,300')
    await qty.fill('bad')
    assert.equal(await value(), '—')
    await play.getByRole('alert').waitFor()
    await qty.fill('12')
    assert.match(await play.locator('.computed').innerText(), /1,540/)
    assert.equal(await value(), '1,540')
    assert.match(await chart.innerText(), /1440/)
    await play.getByLabel('Chart type').selectOption('donut')
    await play.getByLabel('Undo', { exact: true }).click()
    assert.equal(await play.getByLabel('Chart type').inputValue(), 'column')
    await play.getByLabel('Redo', { exact: true }).click()
    await play.locator('.add').click()
    assert.equal(await play.locator('tbody tr').count(), 3)
    await play.locator('tbody tr').last().locator('input').last().fill('1.25')
    assert.equal(await value(), '1,541.25')
    await chart.locator('button').last().click()
    assert(
      await play
        .locator('[data-field]')
        .last()
        .evaluate((el) => el.getBoundingClientRect().top > 0),
    )
    await play.getByLabel('Delete row 3').click()
    if (width <= 800) await play.locator('.reviewtoggle').click()
    const change = play.locator('.change').filter({ hasText: '1,440' })
    await change.getByText('Reject', { exact: true }).click()
    assert.equal(await value(), '1,300')
    await play
      .locator('.change')
      .first()
      .getByText('Accept', { exact: true })
      .click()
    await play.getByLabel('Comments', { exact: true }).click()
    await play.locator('form textarea').fill('Test')
    await play.locator('form button').click()
    await play.getByText('You · Test').waitFor()
    await play.getByText('Resolve', { exact: true }).click()
    await play.getByText('Reopen', { exact: true }).click()
    await play.getByLabel('Reset', { exact: true }).click()
    await play.getByText('Restore sample', { exact: true }).click()
    assert.equal(await play.getByLabel('Chart type').inputValue(), 'column')
    assert(await play.evaluate((el) => el.scrollWidth <= el.clientWidth))
    await play.getByLabel('Home', { exact: true }).click()
    await p.goto(
      (process.env.HOME_TEST_URL || new URL('index.html', out).href) +
        '#playground',
    )
    await play.locator('.title').fill('Temporary title')
    await play.getByLabel('Home', { exact: true }).click()
    await p.locator('.hero .actions button').click()
    assert.equal(await play.locator('.title').inputValue(), 'Temporary title')
    await p.reload()
    assert.equal(
      await play.locator('.title').inputValue(),
      'Packaging supplies report',
    )
    console.log(width, 'PASS')
    await p.close()
  }
} finally {
  await browser.close()
}

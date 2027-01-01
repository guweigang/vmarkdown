// Offline browser regression. Simulate a keyboard reducing the visual viewport
// while leaving the layout viewport intact, and also test resize-both browsers.
import { chromium, webkit, devices } from 'playwright-core'
import assert from 'node:assert/strict'
import { readFileSync, mkdirSync } from 'node:fs'
import { project } from './worker-core.mjs'
import {hostSnapshot} from './host-snapshot.mjs'
const { doc } = await hostSnapshot((await project(
  new File([readFileSync('purchase.md')], 'purchase.md'),
)).raw)
const output = '../dist/web-review'
mkdirSync(output, { recursive: true })
const url = 'https://share.markdocx.app/'
for (const engine of [chromium, webkit]) {
  const browser = await engine.launch(
    engine === chromium ? { executablePath: process.env.CHROME } : {},
  )
  try {
    const p = await browser.newPage({
      ...devices['iPhone 13'],
      colorScheme: 'dark',
      deviceScaleFactor: 2,
    })
    p.setDefaultTimeout(4500)
    p.on('pageerror', (e) => console.log(e.message))
    const threads = []
    for (const [path, file] of [
      ['', 'index.html'],
      ['client.js', 'client.js'],
    ])
      await p.route(url + path, (r) => r.fulfill({ path: file }))
    await p.route(url + 'api', (r) => {
      const { op, parent, text, anchor } = r.request().postDataJSON()
      if (op === 'post') {
        const msg = {
          id: 'a'.repeat(64),
          text,
          author: '我',
          created: Date.now() / 1000,
        }
        if (parent) threads[0].replies.push(msg)
        else threads.push({ ...msg, ...anchor, replies: [] })
        return r.fulfill({ json: { id: msg.id } })
      }
      return r.fulfill({
        json:
          op === 'threads'
            ? { account: '我', threads }
            : { doc, review: true, expires: Date.now() + 86400000 },
      })
    })
    await p.goto(url + '#' + 'b'.repeat(64))
    await p.locator('html.dark article').waitFor()
    for (const [w, h] of [
      [390, 844],
      [320, 568],
      [740, 360],
    ]) {
      threads.length = 0
      await p.setViewportSize({ width: w, height: h })
      await p.reload()
      const para = p.locator('article p').last()
      await para.scrollIntoViewIfNeeded()
      await para.evaluate((el) => {
        const start = el.textContent.indexOf('30 日内')
        getSelection().setBaseAndExtent(
          el.firstChild,
          start,
          el.firstChild,
          start + 5,
        )
      })
      await p.locator('.annotate').tap()
      for (const action of ['comment', 'reply']) {
        if (action === 'reply')
          await p.getByText('回复', { exact: true }).first().tap()
        const box = p.locator('textarea')
        await box.fill(
          action === 'comment'
            ? '付款期限从收到发票开始计算吗？'
            : '请以验收、收票均完成的时间为准。',
        )
        const height = h === 844 ? 460 : h === 568 ? 280 : 205
        await p.evaluate((height) => {
          Object.defineProperty(visualViewport, 'height', {
            value: height,
            configurable: true,
          })
          visualViewport.dispatchEvent(new Event('resize'))
        }, height)
        const check = async (limit) => {
          await p.waitForTimeout(280)
          const rects = await p.evaluate(() => {
            const target = document.querySelector('article p:last-of-type')
            const node = target.querySelector('mark') || target
            const range = document.createRange()
            const i = node.textContent.indexOf('30 日内')
            range.setStart(node.firstChild, i)
            range.setEnd(node.firstChild, i + 5)
            return [
              range.getBoundingClientRect(),
              ...[
                '.discussion',
                'textarea',
                '.composer .primary',
                'header',
              ].map((sel) =>
                document.querySelector(sel).getBoundingClientRect(),
              ),
            ].map((b) => [b.top, b.bottom, b.right])
          })
          console.log(
            engine.name(),
            w,
            action,
            limit,
            JSON.stringify(rects.map((r) => r.map(Math.round))),
          )
          const [q, s, d, b, bar] = rects
          assert(
            q[0] >= bar[1] - 1 &&
              q[1] <= s[0] + 1 &&
              d[1] <= limit + 1 &&
              b[1] <= limit + 1 &&
              b[2] <= w + 1,
          )
          assert(
            await p.evaluate(
              () => document.documentElement.scrollWidth <= innerWidth,
            ),
          )
        }
        await check(height)
        if (w === 390)
          await p.screenshot({
            path: output + '/' + engine.name() + '-' + action + '.png',
            clip: { x: 0, y: 0, width: w, height },
          })
        await p.evaluate(() => {
          delete visualViewport.height
          visualViewport.dispatchEvent(new Event('resize'))
        })
        await p.setViewportSize({ width: w, height })
        await check(height)
        await p.setViewportSize({ width: w, height: h })
        await p.locator('.composer .primary').tap()
        await p.locator('.thread .body').last().waitFor()
        await p.waitForFunction(
          () => document.querySelector('.composer').hidden,
        )
      }
      assert.equal(threads.length, 1)
      assert.equal(threads[0].replies.length, 1)
      assert.equal(threads[0].quote, '30 日内')
    }
  } finally {
    await browser.close()
  }
}

// Temporary PostgreSQL socket only. All browser traffic intercepted locally.
import assert from 'node:assert/strict'
import { createHash, randomBytes } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { chromium } from 'playwright-core'
import { testVman } from './vman-qa.mjs'
import { accountAPI } from './accounts.js'
import { database } from './postgres.mjs'
const dir = process.env.QA_SOCKET
assert.ok(/^\/tmp\/mdx-id\.\w+$/.test(dir))
const { Client } = await import(dir + '/node_modules/pg/lib/index.js').then(
  (m) => m.default,
)
const db = new Client({ host: dir, database: 'postgres', user: 'qa' })
await db.connect()
const read = (f) => readFileSync(f, 'utf8')
const sql = (s) => db.query(s)
const schema = 'qa_' + randomBytes(5).toString('hex')
await sql('CREATE SCHEMA ' + schema + '; SET search_path=' + schema)
const hash = (s) => createHash('sha256').update(s).digest('hex')
const owner = randomBytes(32).toString('hex')
const server = database({
  query: (s, v) => db.query(s, v),
  execute: (s, v) => db.query(s, v),
  transaction: async (f) => {
    await sql('BEGIN')
    try {
      await f({
        query: (s, v) => db.query(s, v),
        execute: (s, v) => db.query(s, v),
      })
      await sql('COMMIT')
    } catch (e) {
      await sql('ROLLBACK')
      throw e
    }
  },
})
const historical = 'f'.repeat(64)
const origin = 'https://share.markdocx.app'
const browser = await chromium.launch({ executablePath: process.env.CHROME })
try {
  await sql(
    read('schema.sql').replace(
      /INSERT OR IGNORE.*/,
      "INSERT INTO accounts VALUES('original',0);",
    ) +
      read('review.sql').replace(
        'id TEXT PRIMARY KEY, link TEXT',
        'seq BIGSERIAL, id TEXT PRIMARY KEY, link TEXT',
      ) +
      read('review-state.sql') +
      `INSERT INTO links VALUES('${historical}','original',1);
      INSERT INTO discussion_messages(id,link,parent,author,body,anchor,created) VALUES
      ('msg','${historical}',NULL,'旧作者','旧批注','{"quote":"历史报价"}',1),
      ('reply','${historical}','msg','旧回复人','旧回复',NULL,2);` +
      read('identity.sql') +
      read('identity.sql') + read('vman.sql') + read('vman.sql'),
  )
  const env = { DB: server, LEGACY_HASH: hash(owner) }
  let last = Promise.resolve()
  const call = (data, h = {}) => {
    const run = last.then(async () => {
      const tasks = []
      const r = await accountAPI(
        { headers: new Headers({ origin, ...h }), json: async () => data },
        env,
        { waitUntil: (p) => tasks.push(p) },
        () =>
          Response.json({
            doc: {
              title: '包装耗材采购报告',
              blocks: Array.from({ length: 80 }, (_, i) => [
                'p',
                read('purchase.md').split('\n')[4] + (i + 1),
              ]),
            },
            rows: [
              {
                id: historical,
                title: '采购年报',
                revoked: true,
                expires: 1000,
              },
            ],
          }),
      )
      await Promise.all(tasks)
      return r
    })
    last = run.catch(() => {})
    return run
  }
  async function device() {
    const p = await browser.newPage({ viewport: { width: 390, height: 844 } })
    p.setDefaultTimeout(4500)
    const c = await p.context().newCDPSession(p)
    await c.send('WebAuthn.enable')
    p.cdp = c
    p.auth = await c.send('WebAuthn.addVirtualAuthenticator', {
      options: {
        protocol: 'ctap2',
        transport: 'internal',
        hasResidentKey: true,
        hasUserVerification: true,
        isUserVerified: true,
        automaticPresenceSimulation: true,
      },
    })
    await p.route('**/*', async (route) => {
      const u = new URL(route.request().url())
      if (u.origin !== origin) return route.abort()
      if (u.pathname === '/api') {
        const data = route.request().postDataJSON()
        const r = await call(data, await route.request().allHeaders())
        console.log(data.op, data.kind || '', r.status)
        return route.fulfill({
          status: r.status,
          headers: Object.fromEntries(r.headers),
          body: await r.text(),
        })
      }
      return route.fulfill({
        path: u.pathname === '/client.js' ? 'client.js' : 'index.html',
      })
    })
    await p.goto(origin + '/read')
    return p
  }
  const click = (p, name) =>
    p.getByRole('button', { name, exact: true }).click()
  const post = (p, op, args = {}) =>
    p.evaluate(
      async (body) =>
        (await fetch('/api', { method: 'POST', body: JSON.stringify(body) }))
          .status,
      { op, ...args },
    )
  const recover = async (p, user, code) => {
    await click(p, '使用恢复码或首次绑定码')
    await p.getByPlaceholder('用户名', { exact: true }).fill(user)
    await p.getByPlaceholder('恢复码或首次绑定码').fill(code)
    await click(p, '验证并绑定新通行密钥')
    await p.locator('code').waitFor()
    await click(p, '已安全保存，继续')
    await p.getByRole('button', { name: '账号设置' }).waitFor()
  }
  const a = await device()
  await click(a, '创建账号')
  await a.getByPlaceholder('用户名', { exact: true }).fill('QaDemo')
  await click(a, '创建通行密钥')
  const code = await a.locator('code').innerText()
  await click(a, '已安全保存，继续')
  await click(a, '退出')
  await click(a, '使用通行密钥登录')
  await click(a, '账号设置')
  await a.getByLabel('昵称').fill('测试昵称')
  await a
    .locator('input[accept*="jpeg"]')
    .setInputFiles('../assets/markdocx-128.png')
  await a.getByAltText('头像', { exact: true }).waitFor()
  await click(a, '保存资料')
  await a.getByText('资料已保存').waitFor()
  assert.equal(
    (
      await sql(
        "SELECT nickname FROM profiles WHERE username='qademo' AND avatar<>''",
      )
    ).rows[0].nickname,
    '测试昵称',
  )
  assert.equal(
    await post(a, 'begin', {
      kind: 'register',
      username: 'QADEMO',
      nickname: 'x',
    }),
    409,
  )
  a.on('dialog', (d) => d.accept())
  await click(a, '验证并添加通行密钥')
  await a.getByPlaceholder('密钥名称，例如个人手机').waitFor()
  const other = a.cdp
  await other.send('WebAuthn.removeVirtualAuthenticator', a.auth)
  await other.send('WebAuthn.enable')
  await other.send('WebAuthn.addVirtualAuthenticator', {
    options: {
      protocol: 'ctap2',
      transport: 'internal',
      hasResidentKey: true,
      hasUserVerification: true,
      isUserVerified: true,
      automaticPresenceSimulation: true,
    },
  })
  await a.getByPlaceholder('密钥名称，例如个人手机').fill('备用设备')
  await click(a, '在此设备创建通行密钥')
  await a.getByText('通行密钥已添加').waitFor()
  assert.equal(
    await a.getByRole('button', { name: '移除', exact: true }).count(),
    2,
  )
  await a.getByRole('button', { name: '移除', exact: true }).first().click()
  await a
    .getByRole('button', { name: '移除', exact: true })
    .first()
    .waitFor({ state: 'hidden' })
  const b = await device()
  const args = { kind: 'recover', username: 'qademo', code }
  assert.equal(await post(b, 'begin', args), 200)
  assert.equal(await post(a, 'status'), 200)
  await recover(b, 'qademo', code)
  assert.equal(await post(a, 'status'), 403)
  assert.equal(await post(a, 'begin', args), 403)
  const mac = await device()
  const legacy = await call({ op: 'legacy', owner })
  assert.equal(legacy.status, 200)
  const cookie = legacy.headers.get('set-cookie').split(';')[0]
  const migration = await call(
    { op: 'firstDevice', expected: '原始管理员' },
    { cookie },
  )
  const ticket = (await migration.json()).code
  await recover(mac, 'guweigang', ticket)
  assert.equal((await call({ op: 'legacy', owner })).status, 403)
  assert.equal((await call({ op: 'status' }, { cookie })).status, 403)
  const native = { 'x-markdocx': 'mac' },
    verifier = randomBytes(32).toString('hex'),
    challenge = hash(verifier)
  assert.equal((await call({ op: 'pair', challenge }, native)).status, 200)
  const desktop = await device()
  await desktop.goto(origin + '/#mac-' + challenge)
  await desktop.getByText('远程登录 · 用手机相机扫码').waitFor()
  await desktop
    .context()
    .grantPermissions(['clipboard-read', 'clipboard-write'])
  await click(desktop, '复制手机授权链接')
  await desktop.getByText('已复制').waitFor()
  const mobileURL = await desktop.evaluate(() => navigator.clipboard.readText())
  assert.equal(mobileURL, origin + '/read?phone=1#mac-' + challenge)
  await click(mac, '退出')
  await mac.getByText('创建账号', { exact: true }).waitFor()
  await mac.goto(mobileURL)
  await click(mac, '用此手机的通行密钥登录')
  await mac.getByText(challenge.slice(0, 8)).waitFor()
  assert.ok(
    (await (await call({ op: 'claim', verifier }, native)).json()).pending,
  )
  await click(mac, '确认登录这台 Mac')
  await mac.getByText('已授权，等待 Mac 领取').waitFor()
  await desktop.getByText('已授权，等待 Mac 领取').waitFor()
  assert.equal(await desktop.locator('svg').count(), 0)
  const claimed = await (await call({ op: 'claim', verifier }, native)).json()
  assert.equal(claimed.account, '原始管理员')
  const auth = { ...native, authorization: 'Bearer ' + claimed.token }
  const status = async () =>
    (await (await call({ op: 'status' }, auth)).json()).profile
  const original = await status()
  assert.equal(original.nickname, '愚者')
  assert.equal(original.username, 'guweigang')
  const avatar = (
    await sql("select avatar from profiles where username='qademo'")
  ).rows[0].avatar
  assert.ok(avatar.startsWith('data:image/jpeg;'))
  const change = {
    op: 'profile',
    expected: claimed.account,
    save: true,
    previous: original.revision,
    username: original.username,
    nickname: '采购组',
    avatar,
  }
  const updated = await (await call(change, auth)).json()
  assert.equal(updated.profile.avatar, avatar)
  assert.equal(updated.keys, undefined)
  assert.equal((await call({ ...change, nickname: 'stale' }, auth)).status, 409)
  assert.equal((await call({ ...change, expected: 'wrong' }, auth)).status, 403)
  const web = async () =>
    mac.evaluate(
      async (expected) =>
        (
          await fetch('/api', {
            method: 'POST',
            body: JSON.stringify({ op: 'profile', expected }),
          })
        ).json(),
      claimed.account,
    )
  await mac.getByText('Mac 已领取登录凭证').waitFor()
  const mobilePage = await browser.newPage({
    hasTouch: true,
    isMobile: true,
    viewport: { width: 390, height: 844 },
  })
  await mobilePage.route('**/*', (r) => {
    const path = new URL(r.request().url()).pathname
    return path === '/api'
      ? r.fulfill({ status: 403, json: {} })
      : r.fulfill({ path: path === '/client.js' ? 'client.js' : 'index.html' })
  })
  await mobilePage.goto(origin + '/read')
  await mobilePage.getByRole('button', { name: '使用通行密钥登录' }).waitFor()
  assert.equal(await mobilePage.getByText('刷新二维码').count(), 0)
  await mobilePage.close()
  const expired = await (await call({ op: 'webPair' })).json()
  await db.query('UPDATE devices SET expires=1 WHERE challenge=$1', [
    expired.challenge,
  ])
  assert.equal(
    (await call({ op: 'webClaim', verifier: expired.verifier })).status,
    410,
  )
  const main = await device()
  await main.setViewportSize({ width: 1280, height: 820 })
  const report = hash('review-qr')
  await sql(
    "INSERT INTO links VALUES('" +
      report +
      "','original',1); INSERT INTO discussion_access VALUES('" +
      report +
      "',1,1)",
  )
  await main.goto(origin + '/read#' + report)
  const icon = main.locator('.reader-account')
  await icon.waitFor()
  const scan = async (trigger, renew = false) => {
    const next = () =>
      main
        .waitForResponse(
          (r) =>
            r.url() === origin + '/api' &&
            r.request().postDataJSON().op === 'webPair',
        )
        .then((r) => r.json())
    let [ticket] = await Promise.all([next(), trigger()])
    const svg = main.locator('svg:has(title:text("MarkDocX QR"))')
    await svg.waitFor()
    if (renew) {
      const old = ticket
      ;[ticket] = await Promise.all([next(), click(main, '刷新二维码')])
      assert.notEqual(old.challenge, ticket.challenge)
      await main.waitForTimeout(180)
      assert.equal(
        (await call({ op: 'webClaim', verifier: old.verifier })).status,
        410,
      )
    }
    assert.equal(ticket.challenge, 'web-' + hash(ticket.verifier))
    await main
      .getByText(ticket.challenge.slice(4, 12), { exact: true })
      .waitFor()
    assert.equal(
      (await call({ op: 'claim', verifier: ticket.verifier }, native)).status,
      410,
    )
    if (renew) await main.screenshot({ path: dir + '/reader-login.png' })
    await mac.goto(origin + '/read?phone=1#' + ticket.challenge)
    await mac
      .getByText(ticket.challenge.slice(4, 12), { exact: true })
      .waitFor()
    await click(mac, '确认登录此浏览器')
    await mac
      .getByText('浏览器已登录', { exact: true })
      .waitFor({ timeout: 8000 })
    assert.equal(
      (await call({ op: 'webClaim', verifier: ticket.verifier })).status,
      410,
    )
    assert.equal(await post(main, 'status'), 200)
  }
  const readerLogin = async () => {
    await icon.click()
    await main.getByRole('menuitem', { name: '扫码登录' }).click()
  }
  await main.evaluate(() => scrollTo(0, 720))
  const y = await main.evaluate(() => scrollY)
  assert.ok(y > 300)
  await scan(readerLogin, true)
  await main.locator('.reader-account[title="已登录 · 采购组"] img').waitFor()
  assert.equal(await icon.locator('img').getAttribute('src'), avatar)
  assert.equal(await main.evaluate(() => scrollY), y)
  const para = main.locator('article p').nth(10)
  await para.evaluate((p) => {
    p.scrollIntoView({ block: 'center' })
    getSelection().setBaseAndExtent(p.firstChild, 0, p.firstChild, 3)
  })
  await main.locator('.annotate').click()
  const draft = main.locator('.composer textarea')
  await draft.fill('核对采购金额 · 草稿')
  const before = await main.evaluate(() => scrollY)
  await post(main, 'logout')
  await main.evaluate(() => window.dispatchEvent(new Event('mdx-session')))
  await draft.waitFor({ state: 'hidden' })
  await scan(() =>
    main.locator('.threads button').filter({ hasText: '扫码登录' }).click(),
  )
  await draft.waitFor()
  assert.equal(await draft.inputValue(), '核对采购金额 · 草稿')
  assert.equal(await main.evaluate(() => scrollY), before)
  await main.screenshot({ path: dir + '/reader-draft.png' })
  await post(main, 'logout')
  await scan(() => main.goto(origin + '/read'))
  await main.getByRole('button', { name: '账号设置' }).waitFor()
  console.log(
    'PASS QR renewal, Mac separation, one-use, avatar + nickname, scroll, draft, account center',
  )
  const current = await web()
  assert.equal(current.nickname, '采购组')
  assert.equal(current.avatar, avatar)
  assert.equal(
    await post(mac, 'profile', {
      ...change,
      previous: current.revision,
      nickname: '愚者',
      avatar: '',
    }),
    200,
  )
  assert.deepEqual(await status(), original)
  assert.equal(
    await post(mac, 'profile', { ...change, previous: current.revision }),
    409,
  )
  console.log('PASS profile sync, conflicts, avatar removal')
  await testVman({mac, call, sql, hash, env, status})
  await desktop.getByText('Mac 已领取登录凭证').waitFor()
  await desktop.reload()
  await desktop.getByText('Mac 已领取登录凭证').waitFor()
  assert.equal(await post(desktop, 'status'), 403)
  assert.deepEqual(await (await call({ op: 'pairStatus', challenge })).json(), {
    state: 'claimed',
  })
  assert.equal((await call({ op: 'pair', challenge }, native)).status, 409)
  assert.equal((await call({ op: 'claim', verifier }, native)).status, 410)
  await sql("UPDATE challenges SET expires=0 WHERE kind='claimed'")
  await desktop.reload()
  await desktop.getByText('配对已结束').waitFor()
  assert.equal(
    (
      await sql(
        "SELECT body FROM discussion_messages m JOIN links l ON l.id=m.link WHERE l.account='original' AND m.parent IS NULL",
      )
    ).rows[0].body,
    '旧批注',
  )
  const history = { op: 'history', id: historical, expected: claimed.account }
  const rows = (await (await call({ op: 'list' }, auth)).json()).rows
  assert.ok(rows[0].hasDiscussion && rows[0].revoked)
  const archive = await (await call(history, auth)).json()
  assert.equal(archive.threads[0].author, '旧作者')
  assert.equal(archive.threads[0].replies[0].text, '旧回复')
  assert.equal((await call(history)).status, 403)
  const stranger = await b.evaluate(
    async () =>
      (
        await (
          await fetch('/api', { method: 'POST', body: '{"op":"status"}' })
        ).json()
      ).account,
  )
  assert.equal(
    await post(b, 'history', { id: historical, expected: stranger }),
    403,
  )
  assert.equal(await post(mac, 'threads', { id: historical }), 403)
  await mac.goto(origin + '/read')
  await click(mac, '查看批注')
  await mac.getByText('旧回复', { exact: true }).waitFor()
  await mac.getByText('历史报价', { exact: true }).waitFor()
  console.log('PASS owner-only historical comments')
  assert.equal((await call({ op: 'logout' }, auth)).status, 200)
  assert.equal((await call({ op: 'status' }, auth)).status, 403)
  assert.equal((await web()).nickname, '愚者')
  console.log('PASS identity + recovery + migration + Mac pairing')
} finally {
  await browser.close()
  await sql('DROP SCHEMA ' + schema + ' CASCADE')
  await db.end()
}

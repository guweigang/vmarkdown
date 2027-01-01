import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
const random = () => randomBytes(32).toString('hex')

export async function testVman({ mac, call, sql, hash, env, status }) {
  const before = await status()
  const expected = '原始管理员'
  const cookie = (await mac.context().cookies()).find(
    (c) => c.name === '__Host-mdx',
  )
  const headers = { cookie: cookie.name + '=' + cookie.value }
  const begin = { op: 'vmanBegin', verifier: random(), mode: 'login' }
  assert.equal((await call(begin)).status, 404)
  const broker = process.env.VMAN_SOURCE
    ? await (
        await import('./vman-broker-qa.mjs')
      ).brokerFixture(process.env.QA_SOCKET)
    : null
  const grants = new Map()
  env.VMAN_EXCHANGE =
    broker?.exchange ??
    (async ({ client, mode, code, verifier }) => {
      const g = grants.get(code)
      grants.delete(code)
      if (
        !g ||
        client !== 'markdocx' ||
        g.mode !== mode ||
        hash(verifier) !== g.challenge
      )
        throw Error('invalid')
      return { account: g.sub, credential: random() }
    })
  assert.equal((await call(begin)).status, 404)
  env.VMAN_PILOT = new Set(['original'])
  const authorize = () =>
    mac.evaluate(async (expected) => {
      const send = async (data) =>
        (
          await fetch('/api', { method: 'POST', body: JSON.stringify(data) })
        ).json()
      const { flow, options } = await send({
        op: 'begin',
        kind: 'vmanAuthorize',
        expected,
      })
      const key = await navigator.credentials.get({
        publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options),
      })
      return (await send({ op: 'finish', flow, response: key.toJSON() })).ticket
    }, expected)
  const start = async (mode, sub, auth = {}, ticket) => {
    const verifier = random()
    const args = { mode, expected, verifier, op: 'vmanBegin', ticket }
    const r = await call(args, auth)
    assert.equal(r.status, 200)
    if (ticket) assert.equal((await call(args, auth)).status, 409)
    const { challenge, state } = await r.json()
    assert.equal(challenge, hash(verifier))
    const code = broker ? await broker.grant(sub, mode, challenge) : random()
    if (!broker) grants.set(code, { mode, challenge, sub })
    return { op: 'vmanFinish', mode, expected, code, state, verifier }
  }
  const sub = random().slice(0, 24)
  const prepare = async (id) => {
    const ticket = await authorize()
    assert.ok(ticket)
    const finish = await start('bind', id, headers, ticket)
    assert.equal((await call(finish)).status, 409)
    const r = await call(finish, headers)
    assert.equal(r.status, 200)
    assert.equal((await call(finish, headers)).status, 410)
    const { state, vmanLabel } = await r.json()
    assert.equal(vmanLabel, id.slice(0, 8))
    return { ...finish, state, op: 'vmanConfirm' }
  }
  const cancelled = await prepare(sub)
  assert.equal(
    (await call({ ...cancelled, op: 'vmanCancel' }, headers)).status,
    200,
  )
  assert.equal((await call(cancelled, headers)).status, 410)
  const unlinked = await call(await start('login', sub))
  assert.equal(unlinked.headers.get('set-cookie'), null)
  assert.deepEqual(await unlinked.json(), { linked: false })
  const first = await prepare(sub),
    second = await prepare(random().slice(0, 24))
  assert.equal((await call(first, headers)).status, 200)
  assert.equal((await call(first, headers)).status, 410)
  assert.equal((await call(second, headers)).status, 409)
  assert.equal(
    (await sql('SELECT count(*) FROM vman_links')).rows[0].count,
    '1',
  )
  const other = random()
  await sql("INSERT INTO accounts VALUES('" + other + "',0)")
  await assert.rejects(
    sql(
      "INSERT INTO vman_links SELECT '" +
        other +
        "',subject_hash,created FROM vman_links",
    ),
    { code: '23505' },
  )
  env.VMAN_PILOT = new Set([other])
  const disabled = await call(await start('login', sub))
  assert.equal(disabled.headers.get('set-cookie'), null)
  assert.equal(
    (await call({ op: 'begin', kind: 'vmanAuthorize', expected }, headers))
      .status,
    404,
  )
  env.VMAN_PILOT = new Set(['original'])
  const login = await start('login', sub)
  assert.equal((await call({ ...login, verifier: random() })).status, 410)
  const session = await call(login)
  assert.equal(session.status, 200)
  assert.equal((await session.json()).account, expected)
  assert.ok(session.headers.get('set-cookie').startsWith('__Host-mdx='))
  assert.equal((await call(login)).status, 410)
  const invalid = await start('login', sub)
  assert.equal((await call({ ...invalid, code: random() })).status, 503)
  const expired = await start('login', sub)
  await sql("UPDATE challenges SET expires=0 WHERE kind LIKE 'vman:%'")
  assert.equal((await call(expired)).status, 410)
  assert.deepEqual(
    (await sql('SELECT action FROM vman_events ORDER BY seq')).rows.map(
      (x) => x.action,
    ),
    ['bind', 'login'],
  )
  delete env.VMAN_EXCHANGE
  assert.equal((await call(begin)).status, 404)
  assert.deepEqual(await status(), before)
  console.log(
    (broker ? 'PASS VMan broker' : 'PASS VMan simulated exchange') +
      ', WebAuthn step-up, cancel, competing binds, replay, expiry, rollback',
  )
}

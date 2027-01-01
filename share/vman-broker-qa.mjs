// Isolated broker integration. Only the host session and unused social providers
// are fixtures. Exercise the neighboring VMan server's real grant/exchange code.
import { build } from 'esbuild'
import { readFile, mkdtemp } from 'node:fs/promises'
import { randomBytes, createHash } from 'node:crypto'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import assert from 'node:assert/strict'

export async function brokerFixture(dir) {
  assert.match(dir, /^\/tmp\/mdx-id\.\w+$/)
  const base = resolve(
    process.env.VMAN_SOURCE || '../../vhttpd/examples/vman-auth',
  )
  const root = await mkdtemp(dir + '/broker-')
  const file = root + '/server.mjs'
  const source = await readFile(base + '/server.mjs', 'utf8')
  const configured = source.replace(
    "guard(client==='mail'||client==='cloud')",
    "guard(client==='mail'||client==='cloud'||client==='markdocx')",
  )
  assert.ok(
    configured.includes("client==='markdocx'"),
    'Review VMan product registration',
  )
  await build({
    stdin: {
      contents: configured.replace(
        'const env = process.env',
        'export const fixtureEnv = {}; const env = fixtureEnv',
      ),
      resolveDir: base,
      sourcefile: 'server.mjs',
    },
    outfile: file,
    platform: 'node',
    format: 'esm',
    bundle: true,
    plugins: [
      {
        name: 'unused-social',
        setup(b) {
          b.onResolve(
            { filter: /^@better-auth\/core\/social-providers$/ },
            () => ({ path: 'stub', namespace: 'fixture' }),
          )
          b.onLoad({ filter: /.*/, namespace: 'fixture' }, () => ({
            contents:
              'export function github(){throw Error()} export function google(){throw Error()}',
          }))
        },
      },
    ],
  })
  const secret = () => randomBytes(32).toString('hex')
  const key = secret()
  assert.ok(configured.includes('const env = process.env'))
  const { http, fixtureEnv } = await import(pathToFileURL(file))
  // esbuild replaced the broker's process.env reference with fixtureEnv.
  Object.assign(fixtureEnv, {
    VMAN_PENDING: root,
    VMAN_ROOT: secret(),
    VMAN_MARKDOCX: key,
    VMAN_MAIL: secret(),
    VMAN_CLOUD: secret(),
  })

  const send = async (path, data, sub, authKey = key) => {
    const headers = {
      'content-type': 'application/json',
      origin: 'https://auth.vman.pub',
      'x-vman': '1',
      cookie: '__Host-vman=fixture',
      authorization: 'Bearer ' + authKey,
    }
    const previous = globalThis.vhttpdHost
    globalThis.vhttpdHost = {
      auth: {
        session: {
          current: () => ({ workspace_id: sub }),
          requireRecent: () => ({
            verified_until: Math.floor(Date.now() / 1000) + 45,
          }),
        },
      },
    }
    try {
      const result = await http({
        path,
        method: 'POST',
        header: (k) => headers[k],
        setHeader() {},
        jsonBody: () => data,
        json: (body, status) => ({ body, status }),
      })
      if (result.status !== 200) throw Error('grant rejected')
      return result.body
    } finally {
      globalThis.vhttpdHost = previous
    }
  }
  const grant = async (sub, mode, challenge, client = 'markdocx') =>
    (
      await send(
        '/api',
        { op: 'grant', client, mode, challenge, expected: sub },
        sub,
      )
    ).code
  const exchange = (data) => send('/internal/exchange', data)
  const verifier = secret(),
    challenge = createHash('sha256').update(verifier).digest('hex'),
    sub = secret().slice(0, 24)
  const args = { client: 'markdocx', mode: 'login', verifier }
  for (const client of ['mail', 'cloud']) {
    const code = await grant(sub, 'login', challenge, client)
    await assert.rejects(exchange({ ...args, code }))
  }
  const code = await grant(sub, 'login', challenge)
  await assert.rejects(
    send('/internal/exchange', { ...args, code }, null, secret()),
  )
  assert.equal((await exchange({ ...args, code })).account, sub)
  await assert.rejects(exchange({ ...args, code }))
  await assert.rejects(
    exchange({ ...args, code: await grant(sub, 'bind', challenge) }),
  )
  await assert.rejects(
    exchange({
      ...args,
      code: await grant(sub, 'login', challenge),
      verifier: secret(),
    }),
  )
  console.log(
    'PASS VMan broker grant/exchange with isolated client registration, product separation and replay checks',
  )
  return { grant, exchange }
}

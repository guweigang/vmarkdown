import { vman } from './vman.js'
import { discussion } from './discussion.js'
import { identity, firstDevice, readProfile } from './identity.js'
const rpID = 'share.markdocx.app',
  origin = 'https://' + rpID
// VJSX supports base64 but not Buffer's base64url alias.
const encodeKey = (key) =>
  Buffer.from(key)
    .toString('base64')
    .replaceAll('+', '-')
    .replaceAll('/', '_')
    .replaceAll('=', '')
const decodeKey = (key) =>
  Buffer.from(
    key
      .replaceAll('-', '+')
      .replaceAll('_', '/')
      .padEnd(Math.ceil(key.length / 4) * 4, '='),
    'base64',
  )
const random = () =>
  Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('hex')
const hash = async (value) =>
  Buffer.from(
    await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value)),
  ).toString('hex')
const valid = (x) => typeof x === 'string' && /^[0-9a-f]{64}$/.test(x)
const cookie = (value, ttl) => ({
  'Set-Cookie':
    '__Host-mdx=' +
    value +
    '; Max-Age=' +
    ttl +
    '; Secure; HttpOnly; SameSite=Strict; Path=/',
})
const reply = (data, status = 200, headers = {}) =>
  Response.json(data, {
    status,
    headers: { ...headers, 'Cache-Control': 'private,no-store' },
  })
const fail = (n) => reply({ error: n }, n)
const view = (id) => ({
  account: id === 'original' ? '原始管理员' : id.slice(0, 10),
})
export async function accountAPI(request, env, ctx, forward) {
  const native = request.headers.get('x-markdocx') === 'mac'
  if (!native && request.headers.get('origin') !== origin) return fail(403)
  const data = await request.json()
  if (!data || typeof data !== 'object') return fail(400)
  const { op, id, code, days, revision, doc } = data
  const q = (sql, ...args) => env.DB.prepare(sql).bind(...args)
  if (op === 'read' || op === 'check') {
    const r = await forward({ op, id, code })
    if (!r.ok) return r
    const review = !!(await q(
      'SELECT enabled FROM discussion_access WHERE link=?',
      id,
    ).first('enabled'))
    const payload=await r.json()
    if(!review && payload.doc)delete payload.doc.suggestions
    return reply({ ...payload, review })
  }
  const token = native
    ? request.headers.get('authorization')?.replace(/^Bearer /, '')
    : request.headers
        .get('cookie')
        ?.match(/(?:^|; )__Host-mdx=([a-f0-9]{64})(?:;|$)/)?.[1]
  const digest = valid(token) ? await hash(token) : ''
  const account = digest
    ? await q(
        'SELECT account FROM sessions WHERE digest=? AND device=? AND expires>unixepoch()',
        digest,
        +native,
      ).first('account')
    : null
  async function issue(uid, steps = [], extra = {}) {
    const key = random(),
      ttl = native ? 2592000 : 28800
    steps.push(
      q(
        'INSERT INTO sessions VALUES(?,?,?,unixepoch()+?)',
        await hash(key),
        uid,
        +native,
        ttl,
      ),
    )
    if (digest) steps.push(q('DELETE FROM sessions WHERE digest=?', digest))
    try {
      await env.DB.batch(steps)
    } catch {
      return fail(409)
    }
    return reply(
      native ? { ...view(uid), token: key } : { ...view(uid), ...extra },
      200,
      native ? {} : cookie(key, ttl),
    )
  }
  const pilot = env.VMAN_PILOT
  const enabled = typeof env.VMAN_EXCHANGE === 'function' && pilot instanceof Set && pilot.size > 0
  if (['vmanBegin', 'vmanFinish', 'vmanConfirm', 'vmanCancel'].includes(op)) {
    if (native || !enabled) return fail(404)
    return vman(data, {
      exchange: env.VMAN_EXCHANGE, pilot, account, digest, db: env.DB, q,
      hash, random, view, valid, issue, fail, reply,
    })
  }
  if (op === 'begin' && data.kind === 'vmanAuthorize' && (!enabled || !pilot.has(account)))
    return fail(404)
  if (
    ['create', 'update', 'revoke', 'approve'].includes(op) &&
    account &&
    data.expected !== view(account).account
  )
    return fail(409)
  if (op === 'logout') {
    if (digest) await q('DELETE FROM sessions WHERE digest=?', digest).run()
    return reply({ ok: true }, 200, cookie('', 0))
  }
  if (op === 'legacy') {
    if (!valid(data.owner) || (await hash(data.owner)) !== env.LEGACY_HASH)
      return fail(403)
    if (await q("SELECT 1 FROM passkeys WHERE account='original'").first())
      return fail(403)
    return issue('original', [
      q("SELECT pg_advisory_xact_lock(hashtext('original'))").requireRow(),
      q(
        "SELECT 1 WHERE NOT EXISTS(SELECT 1 FROM passkeys WHERE account='original')",
      ).requireRow(),
    ])
  }
  // A short-lived receipt is never a session or a WebAuthn flow.
  const receiptId = (challenge) => 'mac-claimed:' + challenge
  const isPair =
    valid(data.challenge) ||
    (typeof data.challenge === 'string' &&
      /^web-[0-9a-f]{64}$/.test(data.challenge))
  if (op === 'pairStatus' && !native && isPair) {
    const state = await q(
      `SELECT CASE
      WHEN EXISTS(SELECT 1 FROM challenges WHERE id=? AND kind='claimed' AND expires>unixepoch()) THEN 'claimed'
      ELSE COALESCE((SELECT CASE WHEN account IS NULL THEN 'pending' ELSE 'approved' END
        FROM devices WHERE challenge=? AND expires>unixepoch()),'expired') END AS state`,
      receiptId(data.challenge),
      data.challenge,
    ).first('state')
    return reply({ state })
  }
  if (op === 'webPair' && !native) {
    if (account) return reply({ signedIn: true })
    const verifier = random()
    const challenge = 'web-' + (await hash(verifier))
    await q('DELETE FROM devices WHERE expires<=unixepoch()').run()
    await q(
      'INSERT INTO devices VALUES(?,NULL,unixepoch()+180)',
      challenge,
    ).run()
    return reply({ verifier, challenge })
  }
  if (op === 'cancelPair' && valid(data.verifier)) {
    const key = (native ? '' : 'web-') + (await hash(data.verifier))
    await q('DELETE FROM devices WHERE challenge=?', key).run()
    return reply({ ok: true })
  }
  if (op === 'pair' && native && valid(data.challenge)) {
    const created = await q(
      'INSERT INTO devices SELECT ?,NULL,unixepoch()+180 WHERE NOT EXISTS(SELECT 1 FROM challenges WHERE id=?) ON CONFLICT DO NOTHING RETURNING challenge',
      data.challenge,
      receiptId(data.challenge),
    ).first()
    return created ? reply({ ok: true }) : fail(409)
  }
  if (op === 'approve' && !native && account && isPair) {
    const approved = await q(
      'UPDATE devices SET account=? WHERE challenge=? AND expires>unixepoch() AND account IS NULL AND EXISTS(SELECT 1 FROM sessions WHERE digest=? AND account=? AND expires>unixepoch()) RETURNING challenge',
      account,
      data.challenge,
      digest,
      account,
    ).first()
    return approved ? reply({ ok: true }) : fail(410)
  }
  if (op === (native ? 'claim' : 'webClaim') && valid(data.verifier)) {
    if (!native && account) return fail(409)
    const challenge = (native ? '' : 'web-') + (await hash(data.verifier))
    const uid = await q(
      'SELECT account FROM devices WHERE challenge=? AND expires>unixepoch()',
      challenge,
    ).first('account')
    if (uid)
      return issue(uid, [
        q('SELECT pg_advisory_xact_lock(hashtext(?))', uid).requireRow(),
        q(
          'DELETE FROM devices WHERE challenge=? AND account=? AND expires>unixepoch() RETURNING account',
          challenge,
          uid,
        ).requireRow(),
        q(
          "INSERT INTO challenges VALUES(?,'','claimed',NULL,unixepoch()+600)",
          receiptId(challenge),
        ),
      ])
    return (await q(
      'SELECT 1 FROM devices WHERE challenge=? AND expires>unixepoch()',
      challenge,
    ).first())
      ? reply({ pending: true })
      : fail(410)
  }
  if (
    op === 'profile' ||
    (!native && ['begin', 'finish', 'firstDevice'].includes(op))
  ) {
    if (op === 'begin')
      ctx.waitUntil(
        env.DB.batch(
          ['devices', 'challenges', 'sessions'].map((t) =>
            env.DB.prepare('DELETE FROM ' + t + ' WHERE expires<=unixepoch()'),
          ),
        ),
      )
    const handle = op === 'firstDevice' ? firstDevice : identity
    return handle(data, {
      q,
      native,
      db: env.DB,
      account,
      digest,
      hash,
      random,
      view,
      reply,
      fail,
      issue,
      encodeKey,
      decodeKey,
      valid,
    })
  }
  if (!account) return fail(403)
  if (op === 'history' && data.expected !== view(account).account)
    return fail(409)
  if (
    ['threads', 'vote', 'post', 'pull', 'history', 'ownerReply', 'resolve'].includes(op)
  )
    return discussion(data, {
      q,
      native,
      broker: env.BROKER,
      account,
      author: view(account).account,
      display: await q(
        'SELECT nickname FROM profiles WHERE account=?',
        account,
      ).first('nickname'),
      forward,
      hash,
      valid,
      fail,
      reply,
    })
  if (op === 'status')
    return reply(
      native
        ? { ...view(account), profile: await readProfile(q, hash, account) }
        : view(account),
    )
  if (op === 'list') {
    const result = await forward({ op, owner: env.BROKER })
    if (!result.ok) return fail(503)
    const { results } = await q(
      'SELECT id,enabled,EXISTS(SELECT 1 FROM discussion_messages m WHERE m.link=links.id) AS discussed FROM links LEFT JOIN discussion_access ON link=id WHERE account=?',
      account,
    ).all()
    const ids = new Map(
      results.map((x) => [
        x.id,
        { review: !!x.enabled, hasDiscussion: !!x.discussed },
      ]),
    )
    return reply({
      ...view(account),
      rows: (await result.json()).rows
        .filter((row) => ids.has(row.id))
        .map((row) => ({ ...row, ...ids.get(row.id) })),
    })
  }
  if (!valid(id)) return fail(400)
  const access = (enabled, rev) =>
    q(
      `INSERT INTO discussion_access VALUES(?,?,?)
    ON CONFLICT(link) DO UPDATE SET enabled=excluded.enabled,revision=excluded.revision
    WHERE excluded.revision>=discussion_access.revision`,
      id,
      +enabled,
      rev,
    ).run()
  if (op === 'create') {
    if (doc?.suggestions && data.review!==true) return fail(400)
    if (!doc || !Array.isArray(doc.blocks) || !doc.blocks.length)
      return fail(400)
    const row = await q(
      'INSERT OR IGNORE INTO links SELECT ?,?,unixepoch() WHERE (SELECT count(*) FROM links WHERE account=?)<100 RETURNING id',
      id,
      account,
      account,
    ).first()
    if (!row) return fail(409)
    const result = await forward({ op, id, doc, code, days, owner: env.BROKER })
    if (result.status === 400 || result.status === 413)
      await q('DELETE FROM links WHERE id=? AND account=?', id, account).run()
    if (result.ok && data.review === true) await access(true, 1)
    return result
  }
  if (
    !['update', 'revoke'].includes(op) ||
    !(await q(
      'SELECT id FROM links WHERE id=? AND account=?',
      id,
      account,
    ).first())
  )
    return fail(403)
  if (!Number.isSafeInteger(revision) || revision < 1) return fail(400)
  // Close the discussion before changing who can read the share.
  const prev = await q(
    'SELECT enabled,revision FROM discussion_access WHERE link=?',
    id,
  ).first()
  if (prev?.enabled && prev.revision !== revision) return fail(409)
  if (prev?.enabled)
    await q(
      'UPDATE discussion_access SET enabled=0 WHERE link=? AND revision<=?',
      id,
      revision,
    ).run()
  const r = await forward({ op, id, code, days, revision, owner: env.BROKER })
  if (r.ok)
    await access(
      op === 'update' &&
        (data.review === true ||
          (data.review === undefined && !!prev?.enabled)),
      revision + 1,
    )
  else if (prev?.enabled && [400, 409].includes(r.status))
    await access(true, prev.revision)
  return r
}

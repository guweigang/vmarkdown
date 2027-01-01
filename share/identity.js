import {
  generateRegistrationOptions,
  generateAuthenticationOptions,
  verifyRegistrationResponse,
  verifyAuthenticationResponse,
} from '@simplewebauthn/server'

const rpID = 'share.markdocx.app',
  origin = 'https://' + rpID
const name = (x) =>
  typeof x === 'string' && /^[a-zA-Z][a-zA-Z0-9_-]{2,29}$/.test(x)
    ? x.toLowerCase()
    : ''
const label = (x) =>
  typeof x === 'string' &&
  x.trim().length <= 40 &&
  !/[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]/.test(x)
    ? x.trim()
    : ''
const lock = (q, uid) =>
  q('SELECT pg_advisory_xact_lock(hashtext(?))', uid).requireRow()
const current = (q, uid, digest) =>
  q(
    'SELECT account FROM sessions WHERE account=? AND digest=? AND expires>unixepoch()',
    uid,
    digest,
  ).requireRow()
const clean = (q, uid) =>
  ['sessions', 'devices', 'passkeys', 'recovery'].map((t) =>
    q('DELETE FROM ' + t + ' WHERE account=?', uid),
  )
const newCode = (random) => random().slice(0, 32).match(/.{4}/g).join('-')
const saveCode = async (q, hash, uid, code, ttl) =>
  q(
    'INSERT INTO recovery VALUES(?,?,unixepoch()+?) ON CONFLICT(account) DO UPDATE SET digest=excluded.digest,expires=excluded.expires',
    uid,
    await hash(code.replaceAll('-', '')),
    ttl,
  )
export async function readProfile(q, hash, account) {
  const row = await q(
    'SELECT username,nickname,avatar FROM profiles WHERE account=?',
    account,
  ).first()
  if (!row) return null
  return {
    ...row,
    revision: await hash(
      JSON.stringify([row.username, row.nickname, row.avatar]),
    ),
  }
}

export async function identity(
  data,
  {
    q,
    db,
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
    native,
    valid,
  },
) {
  const { op, kind } = data
  const username = name(data.username),
    nickname = label(data.nickname)
  const profile = (uid) =>
    q(
      'SELECT username,nickname,avatar FROM profiles WHERE account=?',
      uid,
    ).first()
  const keys = (uid) =>
    q(
      'SELECT p.id,l.label FROM passkeys p LEFT JOIN key_labels l ON l.id=p.id WHERE p.account=? ORDER BY p.id',
      uid,
    )
      .all()
      .then((r) => r.results)
  const matches = account && data.expected === view(account).account
  const guard = () => [lock(q, account), current(q, account, digest)]
  if (op === 'profile') {
    if (!matches) return fail(403)
    if (data.save) {
      const base = await readProfile(q, hash, account)
      if (native && !base) return fail(409)
      if (
        (native || data.previous !== undefined) &&
        data.previous !== (base?.revision || '')
      )
        return fail(409)
      const { avatar } = data
      if (
        !username ||
        !nickname ||
        typeof avatar !== 'string' ||
        avatar.length > 48000 ||
        (avatar &&
          !/^data:image\/jpeg;base64,\/9j\/[a-zA-Z0-9+/]+=*$/.test(avatar))
      )
        return fail(400)
      try {
        await db.batch([
          ...guard(),
          q(
            'INSERT INTO profiles VALUES(?,?,?,?) ON CONFLICT(account) DO UPDATE SET nickname=excluded.nickname,avatar=excluded.avatar WHERE profiles.username=excluded.username AND profiles.nickname=? AND profiles.avatar=? RETURNING account',
            account,
            username,
            nickname,
            avatar,
            base?.nickname || '',
            base?.avatar || '',
          ).requireRow(),
        ])
      } catch {
        return fail(409)
      }
    }
    const currentProfile = await readProfile(q, hash, account)
    return reply(
      native
        ? { ...view(account), profile: currentProfile }
        : { ...currentProfile, keys: await keys(account) },
    )
  }
  if (op === 'begin') {
    const auth = ['login', 'rotate', 'remove', 'authorize', 'vmanAuthorize'].includes(kind)
    if (!auth && !['register', 'recover', 'bind', 'bootstrap'].includes(kind))
      return fail(400)
    const scoped = !['login', 'register', 'recover'].includes(kind)
    if (scoped && !matches) return fail(403)
    let uid = scoped ? account : random()
    const meta = {
      kind,
      session: scoped ? digest : '',
      label: label(data.label) || '通行密钥',
    }
    if (kind === 'register') {
      if (!username || !nickname) return fail(400)
      if (await q('SELECT 1 FROM profiles WHERE username=?', username).first())
        return fail(409)
      Object.assign(meta, { username, nickname })
    }
    if (kind === 'recover') {
      const code = String(data.code || '')
        .toLowerCase()
        .replace(/[\s-]/g, '')
      if (!/^[0-9a-f]{32}$/.test(code)) return fail(403)
      meta.proof = await hash(code)
      uid = await q(
        'SELECT r.account FROM recovery r JOIN profiles p ON r.account=p.account WHERE p.username=? AND r.digest=? AND r.expires>unixepoch()',
        username,
        meta.proof,
      ).first('account')
      if (!uid) return fail(403)
    }
    const ids = scoped ? await keys(uid) : []
    if (kind === 'bootstrap' && (uid !== 'original' || ids.length))
      return fail(403)
    if (kind === 'bind') {
      if (
        !valid(data.ticket) ||
        !(await q(
          "DELETE FROM challenges WHERE id=? AND account=? AND kind='grant' AND challenge=? AND expires>unixepoch() RETURNING id",
          await hash(data.ticket),
          uid,
          digest,
        ).first())
      )
        return fail(403)
    }
    if (kind === 'remove') {
      if (ids.length < 2 || !ids.some((x) => x.id === data.key))
        return fail(409)
      meta.key = data.key
    }
    const credentials = ids.map(({ id }) => ({ id }))
    const options = auth
      ? await generateAuthenticationOptions({
          rpID,
          userVerification: 'required',
          allowCredentials: scoped ? credentials : undefined,
        })
      : await generateRegistrationOptions({
          rpID,
          rpName: 'MarkDocX',
          userName:
            meta.username ||
            (await profile(uid))?.username ||
            view(uid).account,
          userID: new TextEncoder().encode(uid),
          supportedAlgorithmIDs: [-7, -257],
          excludeCredentials: credentials,
          authenticatorSelection: {
            residentKey: 'required',
            userVerification: 'required',
          },
        })
    const flow = random()
    await q(
      'INSERT INTO challenges VALUES(?,?,?,?,unixepoch()+120)',
      flow,
      options.challenge,
      JSON.stringify(meta),
      uid,
    ).run()
    return reply({ flow, options })
  }
  if (op !== 'finish' || !valid(data.flow)) return fail(400)
  const row = await q(
    'DELETE FROM challenges WHERE id=? AND expires>unixepoch() RETURNING *',
    data.flow,
  ).first()
  if (!row || !row.kind.startsWith('{')) return fail(410)
  const m = JSON.parse(row.kind),
    uid = row.account
  if (m.session && (digest !== m.session || uid !== account)) return fail(403)
  const args = {
    response: data.response,
    expectedChallenge: row.challenge,
    expectedOrigin: origin,
    expectedRPID: rpID,
    requireUserVerification: true,
  }
  if (['login', 'rotate', 'remove', 'authorize', 'vmanAuthorize'].includes(m.kind)) {
    const key = await q(
      'SELECT * FROM passkeys WHERE id=?',
      data.response?.id || '',
    ).first()
    if (!key || (m.session && uid !== key.account)) return fail(403)
    let result
    try {
      result = await verifyAuthenticationResponse({
        ...args,
        credential: {
          id: key.id,
          counter: key.counter,
          publicKey: decodeKey(key.key),
        },
      })
    } catch {
      return fail(403)
    }
    if (!result.verified) return fail(403)
    const steps = [
      lock(q, key.account),
      q(
        'UPDATE passkeys SET counter=? WHERE id=? AND counter=? RETURNING id',
        result.authenticationInfo.newCounter,
        key.id,
        key.counter,
      ).requireRow(),
    ]
    if (m.kind === 'login') return issue(key.account, steps)
    steps.push(current(q, uid, digest))
    const out = { ok: true }
    if (m.kind === 'authorize' || m.kind === 'vmanAuthorize') {
      out.ticket = random()
      steps.push(
        q(
          "INSERT INTO challenges VALUES(?,?,?,?,unixepoch()+120)",
          await hash(out.ticket),
          digest,
          m.kind === 'authorize' ? 'grant' : 'vman-grant',
          uid,
        ),
      )
    } else if (m.kind === 'rotate') {
      if (!(await profile(uid))) return fail(400)
      out.recovery = newCode(random)
      steps.push(await saveCode(q, hash, uid, out.recovery, 315360000))
    } else {
      steps.push(
        q(
          'DELETE FROM passkeys WHERE account=? AND id=? AND (SELECT count(*) FROM passkeys WHERE account=?)>1 RETURNING id',
          uid,
          m.key,
          uid,
        ).requireRow(),
        q('DELETE FROM sessions WHERE account=? AND digest<>?', uid, digest),
        q('DELETE FROM devices WHERE account=?', uid),
      )
    }
    await db.batch(steps)
    return reply(out)
  }
  let result
  try {
    result = await verifyRegistrationResponse(args)
  } catch {
    return fail(403)
  }
  if (!result.verified) return fail(403)
  const c = result.registrationInfo.credential,
    steps = [],
    out = {}
  if (m.kind === 'register') {
    steps.push(
      q('INSERT INTO accounts VALUES(?,unixepoch())', uid),
      q("INSERT INTO profiles VALUES(?,?,?,'')", uid, m.username, m.nickname),
    )
  } else if (m.kind === 'recover') {
    steps.push(
      lock(q, uid),
      q(
        'SELECT account FROM recovery WHERE account=? AND digest=? AND expires>unixepoch()',
        uid,
        m.proof,
      ).requireRow(),
      ...clean(q, uid),
    )
  } else if (m.kind === 'bootstrap' || m.kind === 'bind') {
    steps.push(...guard())
    if (m.kind === 'bootstrap')
      steps.push(
        q(
          'SELECT 1 WHERE NOT EXISTS(SELECT 1 FROM passkeys WHERE account=?)',
          uid,
        ).requireRow(),
        ...clean(q, uid),
      )
  } else return fail(403)
  steps.push(
    q(
      'INSERT INTO passkeys VALUES(?,?,?,?)',
      c.id,
      uid,
      encodeKey(c.publicKey),
      c.counter,
    ),
    q('INSERT INTO key_labels VALUES(?,?)', c.id, m.label),
  )
  if (m.kind !== 'bind') {
    out.recovery = newCode(random)
    steps.push(await saveCode(q, hash, uid, out.recovery, 315360000))
  }
  return issue(uid, steps, out)
}

export async function firstDevice(
  data,
  { account, q, digest, random, hash, db, reply, fail },
) {
  if (account !== 'original' || data.expected !== '原始管理员') return fail(403)
  const code = newCode(random)
  await db.batch([
    lock(q, account),
    current(q, account, digest),
    q(
      'SELECT 1 WHERE NOT EXISTS(SELECT 1 FROM passkeys WHERE account=?)',
      account,
    ).requireRow(),
    await saveCode(q, hash, account, code, 600),
  ])
  return reply({ code })
}

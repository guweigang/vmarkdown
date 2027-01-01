// Server-only. The private transport is injected by the deployment, never by the browser.
// State is public to the popup. The verifier stays in the initiating tab.
export async function vman(
  data,
  {
    exchange,
    pilot,
    account,
    digest,
    db,
    q,
    hash,
    random,
    view,
    valid,
    issue,
    fail,
    reply,
  },
) {
  const { op, mode, verifier, state, code } = data
  if (typeof exchange !== 'function') return fail(404)
  if (!valid(verifier) || !['login', 'bind'].includes(mode)) return fail(400)
  const bind = mode === 'bind'
  if (bind ? !account || data.expected !== view(account).account : !!account)
    return fail(409)
  if (bind && !pilot.has(account)) return fail(404)
  const uid = account || ''
  const challenge = await hash(verifier)
  const scope = await hash(JSON.stringify([mode, uid, digest, challenge]))
  const stage = (name) => 'vman:' + name + ':' + scope
  const pending = (key, name, value, seconds) =>
    q(
      'INSERT INTO challenges(id,challenge,kind,account,expires) VALUES(?,?,?,?,unixepoch()+?)',
      key,
      value,
      stage(name),
      account,
      seconds,
    )
  const consume = (key, name) =>
    q(
      "DELETE FROM challenges WHERE id=? AND kind=? AND COALESCE(account,'')=? AND expires>unixepoch() RETURNING challenge",
      key,
      stage(name),
      uid,
    )
  const current = () =>
    q(
      'SELECT account FROM sessions WHERE account=? AND digest=? AND device=0 AND expires>unixepoch() FOR UPDATE',
      uid,
      digest,
    ).requireRow()
  const audit = (id) =>
    q(
      'INSERT INTO vman_events(account,action,created) VALUES(?,?,unixepoch())',
      id,
      mode,
    )
  if (op === 'vmanBegin') {
    const id = random()
    const steps = [
      q(
        "DELETE FROM challenges WHERE expires<=unixepoch() AND kind LIKE 'vman:%'",
      ),
    ]
    if (bind) {
      if (!valid(data.ticket)) return fail(403)
      steps.push(
        current(),
        q(
          "DELETE FROM challenges WHERE id=? AND kind='vman-grant' AND account=? AND challenge=? AND expires>unixepoch() RETURNING id",
          await hash(data.ticket),
          uid,
          digest,
        ).requireRow(),
      )
    }
    steps.push(pending(await hash(id), 'grant', challenge, 120))
    try {
      await db.batch(steps)
    } catch {
      return fail(409)
    }
    return reply({ state: id, challenge, client: 'markdocx', mode })
  }
  if (!valid(state)) return fail(400)
  const key = await hash(state)
  if (op === 'vmanCancel') {
    await db.batch([consume(key, 'grant'), consume(key, 'confirm')])
    return reply({ ok: true })
  }
  if (op === 'vmanConfirm' && bind) {
    const subject = await q(
      'SELECT challenge FROM challenges WHERE id=? AND kind=? AND account=? AND expires>unixepoch()',
      key,
      stage('confirm'),
      uid,
    ).first('challenge')
    if (!valid(subject)) return fail(410)
    try {
      await db.batch([
        current(),
        consume(key, 'confirm').requireRow(),
        q(
          'INSERT INTO vman_links(account,subject_hash,created) VALUES(?,?,unixepoch())',
          uid,
          subject,
        ),
        audit(uid),
      ])
    } catch {
      return fail(409)
    }
    return reply({ linked: true })
  }
  if (op !== 'vmanFinish' || !valid(code)) return fail(400)
  if ((await consume(key, 'grant').first('challenge')) !== challenge)
    return fail(410)
  let result
  try {
    result = await exchange({ client: 'markdocx', mode, code, verifier })
  } catch {
    return fail(503)
  }
  // Never use a public username, email or credential as a local account ID.
  const sub = result?.account
  if (
    typeof sub !== 'string' ||
    !/^[a-f0-9]{24,64}$/.test(sub) ||
    !valid(result.credential)
  )
    return fail(403)
  const subject = await hash('https://auth.vman.pub|' + sub)
  if (bind) {
    const confirm = random()
    try {
      await db.batch([
        current(),
        pending(await hash(confirm), 'confirm', subject, 60),
      ])
    } catch {
      return fail(409)
    }
    return reply({ state: confirm, ...view(uid), vmanLabel: sub.slice(0, 8) })
  }
  const linked = await q(
    'SELECT account FROM vman_links WHERE subject_hash=?',
    subject,
  ).first('account')
  if (!linked || !pilot.has(linked)) return reply({ linked: false })
  return issue(linked, [
    q(
      'SELECT account FROM vman_links WHERE account=? AND subject_hash=? FOR UPDATE',
      linked,
      subject,
    ).requireRow(),
    audit(linked),
  ])
}

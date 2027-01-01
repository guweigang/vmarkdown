// Only verified snapshot coordinates and server-derived aliases are persisted.
export function locate(doc,a){
  if(!a)return
  const {block,row,col,start,end,quote}=a
  if(!Number.isInteger(block)||!doc.blocks[block])return
  const [type,data]=doc.blocks[block]
  if(type==='img')return
  let field=data,cells=[]
  if(type==='table'){
    if(!Number.isInteger(row)||!Number.isInteger(col))return
    cells=data[row]
    field=cells?.[col]
  }
  if(typeof field!=='string'||!Number.isInteger(start)||!Number.isInteger(end)||
    start<0||end>field.length||end<=start||end-start>500||field.slice(start,end)!==quote||
    !quote.trim()||/[\uD800-\uDBFF]$|^[\uDC00-\uDFFF]/.test(quote))return
  const anchor={block,row:cells.length?row:-1,col:cells.length?col:-1,start,end,quote,field,prefix:field.slice(0,start),cells}
  const json=JSON.stringify(anchor)
  if(json.length<=16000)return json
}

export async function discussion(data,{q,native,broker,account,author,display,forward,hash,valid,fail,reply}){
  const {op,id,code,parent=null}=data
  if(!valid(id))return fail(400)
  const owner=await q('SELECT account FROM links WHERE id=?',id).first('account')
  if(op==='pull'||op==='history'){
    if(owner!==account)return fail(403)
  }else{
    if(!await q('SELECT enabled FROM discussion_access WHERE link=?',id).first('enabled'))return fail(403)
    const direct=op==='ownerReply'||(op==='resolve'&&native)
    if((direct||op==='resolve')&&owner!==account)return fail(403)
    if(direct){
      if(!native||!valid(parent))return fail(403)
      const list=await forward({op:'list',owner:broker})
      if(!list.ok)return fail(503)
      const row=(await list.json()).rows.find(x=>x.id===id)
      if(!row||row.revoked||row.expires<=Date.now())return fail(410)
    }
    const check=direct?null:await forward({op:op==='vote'||op==='post'&&!parent?'read':'check',id,code})
    if(check&&!check.ok)return fail(check.status)
    if(!direct&&op!=='threads'&&data.expected!==author)return fail(409)
    if(op==='vote'){
      const {key,approve}=data
      if(!valid(key)||typeof approve!=='boolean'||parent!==null)return fail(400)
      const item=(await check.json()).doc?.suggestions?.find(s=>s.key===key)
      if(!item)return fail(409)
      const voter=await hash(['voter',id,account].join('/'))
      const ballot=await hash(['vote',id,key,account].join('/'))
      const anchor=JSON.stringify({vote:key,voter,label:item.label,approve})
      await q(`INSERT OR IGNORE INTO discussion_messages
        SELECT ?,?,?,?,?,?,unixepoch() WHERE EXISTS (SELECT 1 FROM discussion_access WHERE link=? AND enabled=1)
        AND (SELECT count(*) FROM discussion_messages WHERE link=?)<300`,
        ballot,id,null,display||author,approve?'赞成':'反对',anchor,id,id).run()
      const saved=await q('SELECT anchor FROM discussion_messages WHERE link=? AND id=?',id,ballot).first()
      return saved?.anchor===anchor?reply({id:ballot}):fail(409)
    }
    if(parent!==null){
      if(!valid(parent))return fail(400)
      const root=await q('SELECT anchor FROM discussion_messages WHERE link=? AND id=? AND parent IS NULL',id,parent).first()
      if(!root || JSON.parse(root.anchor).vote)return fail(400)
    }
    if(op==='resolve'){
      const {version,count}=data
      // Objective-C boxes C comparisons as numeric NSNumber values.
      const closed=native&&[0,1].includes(data.closed)?Boolean(data.closed):data.closed
      if(!valid(parent)||typeof closed!=='boolean'||!Number.isSafeInteger(version)||!Number.isSafeInteger(count))return fail(400)
      // Verify and update in a single statement. A concurrent reply invalidates a close.
      const row=await q(`INSERT INTO discussion_state(root,version,resolved)
        SELECT id,?,? FROM discussion_messages WHERE link=? AND id=? AND parent IS NULL
          AND EXISTS(SELECT 1 FROM discussion_access WHERE link=? AND enabled=1)
          AND (SELECT count(*) FROM discussion_messages WHERE parent=?)=?
          AND coalesce((SELECT version FROM discussion_state WHERE root=?),0)=?
          AND (coalesce((SELECT resolved FROM discussion_state WHERE root=?),'')='')=?
        ON CONFLICT(root) DO UPDATE SET version=excluded.version,resolved=excluded.resolved
        RETURNING version`,version+1,closed?(display||author):'',id,parent,id,parent,count,parent,version,parent,+closed).first()
      return row?reply(row):fail(409)
    }
    if(op==='post'||op==='ownerReply'){
      if(!valid(data.request)||typeof data.text!=='string'||!data.text.trim()||data.text.length>1500||data.text.includes('\0'))return fail(400)
      const key=await hash([account,id,data.request].join('/'))
      let anchor=null
      if(parent!==null){
        if(!valid(parent)||!await q('SELECT id FROM discussion_messages WHERE link=? AND id=? AND parent IS NULL',id,parent).first())return fail(400)
      }else{
        anchor=locate((await check.json()).doc,data.anchor)
        if(!anchor)return fail(400)
      }
      await q(`INSERT OR IGNORE INTO discussion_messages
        SELECT ?,?,?,?,?,?,unixepoch() WHERE EXISTS (SELECT 1 FROM discussion_access WHERE link=? AND enabled=1)
        AND NOT EXISTS(SELECT 1 FROM discussion_state WHERE root=? AND resolved!='')
        AND (SELECT count(*) FROM discussion_messages WHERE link=?)<300`,
        key,id,parent,display||author,data.text.trim(),anchor,id,parent,id).run()
      const saved=await q('SELECT body,parent,anchor FROM discussion_messages WHERE id=?',key).first()
      if(!saved||saved.body!==data.text.trim()||saved.parent!==parent||saved.anchor!==anchor)return fail(409)
      return reply({id:key})
    }
  }
  const {results}=await q(`SELECT m.id,m.parent,m.author,m.body AS text,m.anchor,m.created,
     coalesce(s.resolved,'') AS resolved,coalesce(s.version,0) AS version
     FROM discussion_messages m LEFT JOIN discussion_state s ON s.root=m.id
     WHERE m.link=? ORDER BY m.rowid`,id).all()
  const threads=new Map(), votes=[]
  const voter=await hash(['voter',id,account].join('/'))
  for(const {parent,anchor,...m} of results){
    if(parent)threads.get(parent)?.replies.push(m)
    else {
      const a=JSON.parse(anchor)
      if(a.vote)votes.push({id:m.id,key:a.vote,author:m.author,approve:a.approve,mine:a.voter===voter,label:a.label,created:m.created})
      else threads.set(m.id,{...m,...a,replies:[]})
    }
  }
  return reply({threads:[...threads.values()],votes,account:author,owner:account===owner})
}

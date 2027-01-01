// Only the fixed statements in accounts.js and discussion.js enter this adapter.
// Bind values separately. The VHTTPD PostgreSQL driver returns strings and
// represents SQL NULL as an empty string. Preserve null for nullable fields.
export function postgresStatement(input,values) {
  let sql=input.trim().replaceAll('unixepoch()', 'floor(extract(epoch from now()))::bigint')
    .replace('ORDER BY m.rowid','ORDER BY m.seq')
    .replace("),'')='')=?", "),'')='')=(?::integer=1)")
  if(sql.startsWith('INSERT OR IGNORE INTO links '))
    sql=sql.replace('INSERT OR IGNORE','INSERT').replace(' RETURNING id',' ON CONFLICT(id) DO NOTHING RETURNING id')
  if(sql.startsWith('INSERT OR IGNORE INTO discussion_messages'))
    sql=sql.replace('INSERT OR IGNORE INTO discussion_messages','INSERT INTO discussion_messages(id,link,parent,author,body,anchor,created)')+' ON CONFLICT(id) DO NOTHING'
  const params=[]
  let n=0
  sql=sql.replace(/\?/g,()=>{
    const v=values[n++]
    if(v===null)return 'NULL'
    if(typeof v!=='string'&&!Number.isSafeInteger(v))throw Error('Invalid parameter')
    params.push(String(v))
    return '$'+params.length+(typeof v==='number'?'::bigint':'')
  })
  if(values.length!==n)throw Error('Parameter count mismatch')
  return {sql,params}
}

export function database(db) {
  function prepare(input) {
    const bind=(...values)=>{
      const {sql,params}=postgresStatement(input,values)
      async function all(){
        const {rows}=await db.query(sql,params)
        for(const row of rows){
          for(const key of ['counter','enabled','revision','created','version','expires'])
            if(key in row)row[key]=Number(row[key])
          if('discussed' in row)row.discussed=['t','true','1',true].includes(row.discussed)
          for(const key of ['parent','anchor','account'])if(row[key]==='')row[key]=null
        }
        return {results:rows}
      }
      return {all,requireRow:()=>({run:async tx=>{
        if(!(await tx.query(sql,params)).rows.length)throw Error('Account state changed')
      }}),run:(tx=db)=>tx.execute(sql,params),async first(key){
        const row=(await all()).results[0]
        return (key?row?.[key]:row)??null
      }}
    }
    return {bind,run:tx=>bind().run(tx)}
  }
  return {prepare,batch:stmts=>db.transaction(async tx=>{
    for(const stmt of stmts)await stmt.run(tx)
  })}
}

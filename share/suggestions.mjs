// Only whole, visible snapshot fields are eligible. Reject extra metadata.
export function validSuggestions(items,blocks){
  const seen=new Set()
  return Array.isArray(items)&&items.length<=100&&items.every(s=>{
    if(!s||Object.keys(s).sort().join()!=='block,col,key,label,quote,replacement,row')return false
    const {key,label,block,row,col,quote,replacement}=s
    if(typeof key!=='string'||!/^[0-9a-f]{64}$/.test(key)||seen.has(key)||
      typeof label!=='string'||label.length>32||![block,row,col].every(Number.isSafeInteger)||
      typeof quote!=='string'||!quote||quote.length>5000||typeof replacement!=='string'||
      !replacement.trim()||replacement.length>5000||quote===replacement)return false
    seen.add(key)
    const [kind,field]=blocks[block]||[]
    if(kind==='table')return row>0&&col>=0&&/^T\d+\.[A-Z]+\d+$/.test(label)&&field[row]?.[col]===quote
    return row===-1&&col===-1&&/^L\d+$/.test(label)&&kind==='p'&&field===quote
  })
}

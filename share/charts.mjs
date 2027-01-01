// The image at the original block index remains the compatibility fallback.
// Only the host's finite, declarative vocabulary can reach the chart renderer.
export function validCharts(charts, blocks) {
  if (!charts || typeof charts !== 'object' || Array.isArray(charts)) return false
  const number = s => typeof s==='string' && /^\d{1,10}(\.\d{1,4})?$/.test(s)
  const label = s => typeof s==='string' && s.length<=200 && !/[\x00-\x1f]/.test(s)
  const address = s => {
    if(s==='') return true
    if(typeof s!=='string' || !/^\d{1,4},\d{1,3},\d{1,2}$/.test(s)) return false
    const [i,r,c]=s.split(',').map(Number)
    return blocks[i]?.[0]==='table' && typeof blocks[i][1][r]?.[c]==='string'
  }
  for(const [i,nodes] of Object.entries(charts)){
    if(!/^\d+$/.test(i)||blocks[i]?.[0]!=='img'||!Array.isArray(nodes)||nodes.length>20) return false
    let pos=0
    function visit(depth){
      const n=nodes[pos++]
      if(!n||depth>4||!label(n.label)||!label(n.value)||!Array.isArray(n.sources)||!n.sources.every(address))return false
      if(['stack','row'].includes(n.kind)){
        if(!Number.isInteger(n.count)||n.count<1||n.count>(n.kind==='row'?3:8))return false
        for(let j=0;j<n.count;j++) if(!visit(depth+1))return false
        return true
      }
      if(['title','text','metric'].includes(n.kind))return true
      if(!['chart','bars','columns'].includes(n.kind))return false
      if(n.series!=null && !Array.isArray(n.series))return false
      if(n.series?.length){
        const count=n.points?.length/2
        return n.kind==='chart' && ['grouped','lines','dual','combo','percent'].includes(n.value)
          && ['ocean','sun','forest'].includes(n.theme) && n.series.length===2
          && n.series.every(s=>label(s)&&s.length>0&&[...s].length<=16) && n.series[0]!==n.series[1]
          && Array.isArray(n.points) && Number.isInteger(count) && count>=1 && count<=256
          && n.sources.length===2*count && n.points.every((p,i)=>p&&label(p.label)&&number(p.value)&&p.label===n.points[i%count].label)
      }
      if(n.kind==='chart'&&!['column','bar','line','area','pie','donut','scatter'].includes(n.value)) return false
      return Array.isArray(n.points)&&n.points.length>0&&n.points.length<=(n.kind==='chart'?256:6)&&
        n.points.every(p=>p&&label(p.label)&&number(p.value))&&Array.isArray(n.xs)&&
        (n.xs.length===0||(n.value==='scatter'&&n.xs.length===n.points.length&&n.xs.every(number)))
    }
    if(!visit(1)||pos!==nodes.length)return false
  }
  return true
}

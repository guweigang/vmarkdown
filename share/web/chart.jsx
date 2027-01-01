import React,{useEffect,useRef,useState,useSyncExternalStore} from 'react'
import * as charts from 'echarts/core'
import {BarChart,LineChart,PieChart,ScatterChart} from 'echarts/charts'
import {GridComponent,TooltipComponent} from 'echarts/components'
import {SVGRenderer} from 'echarts/renderers'
charts.use([BarChart,LineChart,PieChart,ScatterChart,GridComponent,TooltipComponent,SVGRenderer])

const highlights=new WeakMap()
function jump(root,field) {
  if(!field)return
  const paper=root.closest('article')
  const cell=paper?.querySelector('[data-field="'+field+'"]')
  if(!cell)return
  highlights.get(paper)?.cancel()
  cell.scrollIntoView({block:'center',inline:'nearest'})
  highlights.set(paper,cell.animate([{background:'#368af080',outline:'2px solid #3388ef'},{background:'transparent',outline:'2px solid transparent'}],1500))
}
const light=['#0b8784','#4978ce','#d38035','#9659a4','#368b54','#c25368']
const dark=['#50cbc2','#86afff','#ffb765','#dca3ec','#80cc91','#ff8c9d']
function watchTheme(refresh){
  const observer=new MutationObserver(refresh)
  observer.observe(document.documentElement,{attributes:true,attributeFilter:['class']})
  return ()=>observer.disconnect()
}
function Plot({node:n}){
  const colors=useSyncExternalStore(watchTheme,()=>document.documentElement.classList.contains('dark')?dark:light)
  const ref=useRef()
  useEffect(()=>{
    const el=ref.current
    const chart=charts.init(el,null,{renderer:'svg'})
    const type=n.kind==='chart'?n.value:n.kind==='bars'?'bar':'column'
    const pie=['pie','donut'].includes(type), horiz=type==='bar'
    const values=n.points.map(p=>+p.value)
    const numeric={type:'value',show:false,min:0,max:Math.max(.0001,...values)*1.1}
    const category={type:'category',show:false,data:n.points.map((_,i)=>i),inverse:horiz}
    const data=n.points.map((p,i)=>({name:p.label,value:n.xs.length?[+n.xs[i],+p.value]:+p.value,itemStyle:{color:colors[i%colors.length]}}))
    const series=pie?{type:'pie',radius:type==='pie'?'100%':['55%','100%'],label:{show:false},stillShowZeroSum:false,showEmptyCircle:false}:
      horiz||type==='column'?{type:'bar',barWidth:'62%'}:
      {type:type==='scatter'?'scatter':'line',symbol:'circle',symbolSize:values.length>80?0:values.length>24?4:9,lineStyle:{color:colors[0]},areaStyle:type==='area'?{color:colors[0],opacity:.2}:undefined}
    chart.setOption({animation:false,tooltip:{renderMode:'richText',confine:true,show:!matchMedia('(pointer: coarse)').matches,hideDelay:0,formatter:p=>n.points[p.dataIndex].label+'  '+n.points[p.dataIndex].value},
      ...(pie?{}:{grid:{top:6,right:6,left:6,bottom:6},xAxis:horiz?numeric:n.xs.length?{...numeric,max:Math.max(.0001,...n.xs.map(Number))*1.1}:category,yAxis:horiz?category:numeric}),
      series:[{...series,data}]})
    chart.on('click',p=>jump(el,n.sources[p.dataIndex]))
    const observer=new ResizeObserver(()=>chart.resize())
    observer.observe(el)
    return ()=>{observer.disconnect();chart.dispose()}
  },[n,colors])
  return <div style={{minWidth:0}}><strong>{n.label}</strong><div ref={ref} style={{height:132}}/>
    {n.points.map((p,i)=><button type="button" key={i} disabled={!n.sources[i]} onClick={e=>jump(e.currentTarget,n.sources[i])}
      style={{display:'flex',textAlign:'left',gap:7,alignItems:'center',width:'100%',padding:'3px 0'}}>
      <span style={{background:colors[i%colors.length],width:9,height:9,borderRadius:2,flexShrink:0}}/>{p.label}
      <b style={{marginLeft:'auto'}}>{n.xs.length?n.xs[i]+' / ':''}{p.value}</b></button>)}
  </div>
}
export function Dashboard({nodes}){
  let i=0
  function render(){
    const key=i,n=nodes[i++]
    if(['row','stack'].includes(n.kind)){
      const metrics=n.kind==='row' && nodes.slice(i,i+n.count).every(child=>child.kind==='metric')
      const columns=metrics?'repeat('+n.count+',minmax(0,1fr))':n.kind==='row'?'repeat(auto-fit,minmax(min(156px,100%),1fr))':'1fr'
      return <div key={key} style={{display:'grid',gap:metrics?7:14,gridTemplateColumns:columns}}>{Array.from({length:n.count},render)}</div>
    }
    if(n.kind==='title')return <strong key={key} style={{fontSize:18}}>{n.label}</strong>
    if(n.kind==='text')return <span key={key}>{n.label}</span>
    if(n.kind==='metric')return <button key={key} type="button" disabled={!n.sources[0]} onClick={e=>jump(e.currentTarget,n.sources[0])} style={{padding:8,minWidth:0,textAlign:'left',background:'#12948e18',borderRadius:6}}>{n.label}<b style={{display:'block',fontSize:'clamp(14px,4.4vw,19px)'}}>{n.value}</b></button>
    if(n.series?.length)return <Pair key={key} node={n}/>
    return <Plot key={key} node={n}/>
  }
  return <section data-chart="1" style={{margin:'24px 0',fontSize:'clamp(12px,3.5vw,14px)',overflowWrap:'anywhere'}}>{render()}</section>
}

const palettes={
  ocean:[['#08817c','#456dce'],['#50cbc2','#90b4ff']],
  sun:[['#ce6319','#9148b2'],['#ffb960','#e59afa']],
  forest:[['#388351','#c7563a'],['#91d685','#ff9c84']]
}

function Pair({node:n}){
  const night=useSyncExternalStore(watchTheme,()=>document.documentElement.classList.contains('dark'))
  const colors=palettes[n.theme][+night]
  const ref=useRef()
  const count=n.points.length/2
  const percent=n.value==='percent', dual=n.value==='dual'
  const values=n.points.map(p=>+p.value)
  const dense=count>6
  // Keep global indices for bindings, including after a resize or a partial last page.
  const [capacity,setCapacity]=useState(12)
  const [anchor,setAnchor]=useState(0)
  useEffect(()=>{
    const el=ref.current
    const measure=()=>{
      const space=el.clientWidth-92
      setCapacity(space>=576?24:space>=384?16:space>=288?12:space>=240?8:space>=180?6:4)
    }
    measure()
    const observer=new ResizeObserver(measure)
    observer.observe(el)
    return ()=>observer.disconnect()
  },[])
  const paged=count>12 && count>capacity
  const start=paged&&anchor>=0?Math.floor(Math.min(anchor,count-1)/capacity)*capacity:0
  const end=paged&&anchor>=0?Math.min(start+capacity,count):count
  const visible=end-start
  const fraction=i=>{
    const k=i%count, total=values[k]+values[k+count]
    return total?100*values[i]/total:null
  }
  useEffect(()=>{
    const el=ref.current
    const chart=charts.init(el,null,{renderer:'svg'})
    const peaks=n.series.map((_,j)=>Math.max(.0001,...(dual?values.slice(j*count,(j+1)*count):values))*1.1)
    const axis=j=>({type:'value',min:0,max:percent?100:peaks[j],interval:percent?50:peaks[j]/2,
      axisLabel:{fontSize:10,color:night?'#b3c5d6':'#465f6d',formatter:x=>Number(x.toPrecision(4))+(percent?'%':'')},
      splitLine:{show:j===0,lineStyle:{color:night?'#384750':'#e3e9ec'}}})
    chart.setOption({animation:false,tooltip:{renderMode:'richText',confine:true,show:!matchMedia('(pointer: coarse)').matches,hideDelay:0,
      formatter:p=>n.points[start+p.dataIndex].label+' · '+n.series[p.seriesIndex]+'  '+n.points[p.seriesIndex*count+start+p.dataIndex].value},
      grid:{left:46,right:46,top:14,bottom:dense?26:12},
      xAxis:{type:'category',show:dense,axisTick:{show:false},axisLine:{show:false},
        axisLabel:{margin:11,interval:i=>{
          const step=Math.max(1,Math.ceil((count<=12?15:String(end).length*7+7)*visible/Math.max(1,chart.getWidth()-92)))
          return i===visible-1 || (i%step===0 && i+step<=visible-1)
        },showMinLabel:true,showMaxLabel:true,
          fontSize:10,color:night?'#b3c5d6':'#465f6d',formatter:(_,i)=>String(start+i+1)},
        data:Array.from({length:visible},(_,i)=>String(start+i+1))},
      yAxis:dual?[axis(0),axis(1)]:[axis(0)],
      series:n.series.map((name,j)=>({
        type:n.value==='lines'||(j===1&&(dual||n.value==='combo'))?'line':'bar',
        yAxisIndex:dual?j:0,name,stack:percent?'total':undefined,
        barWidth:n.value==='grouped'?'30%':'62%',barGap:'16.67%',symbol:'circle',showAllSymbol:true,symbolSize:visible>80?0:visible>32?3:visible>16?6:8,
        itemStyle:{color:colors[j]},lineStyle:{color:colors[j]},
        data:values.slice(j*count+start,j*count+end).map((v,i)=>percent?fraction(j*count+start+i)??0:v)
      }))})
    chart.on('click',p=>{if(p.componentType==='series'){chart.dispatchAction({type:'hideTip'});jump(el,n.sources[p.seriesIndex*count+start+p.dataIndex])}})
    const observer=new ResizeObserver(()=>chart.resize())
    observer.observe(el)
    return ()=>{observer.disconnect();chart.dispose()}
  },[n,night,start,end])
  return <div style={{minWidth:0}}><strong style={{fontSize:17}}>{n.label}</strong>
    {paged&&<div style={{marginTop:10,display:'flex',alignItems:'center',gap:6,flexWrap:'wrap',fontSize:13}}>
      <select aria-label="显示范围" value={anchor<0?-1:start} onChange={e=>setAnchor(+e.target.value)}
        style={{padding:'5px 8px',height:34,borderRadius:8,background:'#8799aa1c',color:'inherit',maxWidth:'100%'}}>
        <option value={-1}>全部 {count} 组</option>
        {Array.from({length:Math.ceil(count/capacity)},(_,i)=>i*capacity).map(k=>
          <option key={k} value={k}>{k+1}–{Math.min(k+capacity,count)} / {count} 组</option>)}
      </select>
      <div style={{display:'flex',marginLeft:'auto',gap:6}}>
        <button style={{padding:"7px",borderRadius:8,background:"#8799aa1c",opacity:anchor>=0&&!start ? .4 : 1}} type="button" aria-label="上一段" disabled={anchor>=0&&!start} onClick={()=>setAnchor(anchor<0?Math.floor((count-1)/capacity)*capacity:start-capacity)}>上一段</button>
        <button style={{padding:"7px",borderRadius:8,background:"#8799aa1c",opacity:anchor>=0&&end===count ? .4 : 1}} type="button" aria-label="下一段" disabled={anchor>=0&&end===count} onClick={()=>setAnchor(anchor<0?0:end)}>下一段</button>
      </div>
    </div>}
    <div style={{display:'flex',marginTop:12}}>{n.series.map((s,j)=><strong key={j} style={{width:'50%',color:colors[j]}}>■ {s}{dual?(j?' →':' ←'):''}</strong>)}</div>
    <div ref={ref} style={{height:184}}/>
    <div key={start+'-'+end} data-details style={{display:'grid',gridTemplateColumns:dense?'repeat(auto-fit,minmax(min(144px,100%),1fr))':'repeat('+count+',minmax(0,1fr))',padding:dense?0:'0 46px',fontSize:12,
      ...(dense?{gap:'6px 10px',maxHeight:380,overflowY:'auto'}:{})}}>
      {n.points.slice(start,end).map((p,k)=><div key={k} style={dense?{minWidth:0,borderTop:'1px solid #8799aa40',paddingTop:4,display:'grid',gridTemplateColumns:'repeat(2,minmax(0,1fr))'}:{}}>
        <span title={p.label} style={dense?{gridColumn:'1/-1',overflowWrap:'anywhere'}:{}}>
          {dense&&<span style={{opacity:.65,marginRight:8}}>{start+k+1}</span>}{p.label}</span>
        {n.series.map((s,j)=>{
          const i=j*count+start+k
          const label=percent?(fraction(i)==null?'—':fraction(i).toFixed(1)+'%'):n.points[i].value
          return <button type="button" key={j} title={s+' · '+n.points[i].value} aria-label={[p.label,s,label].join(' ')}
            disabled={!n.sources[i]} onClick={e=>jump(e.currentTarget,n.sources[i])}
            style={{display:'block',width:'100%',textAlign:'left',minHeight:32,fontWeight:650,color:colors[j],overflowWrap:'anywhere'}}>{label}</button>
        })}
      </div>)}
    </div>
  </div>
}

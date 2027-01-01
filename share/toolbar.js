// Original MarkDocX window prototype glyphs. Only static markup belongs here.
const icons={
view:'<rect x="1.8" y="3.5" width="20.4" height="17" rx="3"/><path d="M9 4v16M5 8h1M5 11h1M5 14h1"/>',
add:'<rect x="3" y="3" width="18" height="18" rx="3"/><path d="M7 12h10M12 7v10"/>',
table:'<rect x="1.5" y="4" width="21" height="16" rx="2"/><path d="M2 9h20M2 14h20M9 4v16"/>',
text:'<rect x="2" y="4" width="20" height="16" rx="2" stroke-dasharray="9 3"/><path d="M8 9h8M12 9v7M10 16h4"/>',
image:'<rect x="2" y="4" width="20" height="16" rx="3"/><circle cx="8" cy="9" r="1.5"/><path d="m3 17 5-4 3 2 5-6 6 7"/>',
review:'<path d="M5 4h14q3 0 3 3v9q0 2-3 2h-6l-5 4v-4H5q-3 0-3-3V7q0-3 3-3ZM7 9h10M7 13h6"/>',
share:'<path d="M7 8H5a2 2 0 0 0-2 2v10q0 2 2 2h14q2 0 2-2V10q0-2-2-2h-2M12 15V2m-4 4 4-4 4 4"/>',
format:'<path d="m3 12 9-9 8 8-4 4-4-1 1 4-2 2-3-3-4 4a2 2 0 0 1-3-3l4-4zM9 6l8 8M15 6l4-4 3 3-4 4"/>',
doc:'<path d="M5 2h9l5 5v15H5zM14 2v6h5M9 12h6M9 16h6"/>',
}

export function readerTools(tools,aside,paper,url,expires){
  const header=tools.parentElement
  const title=header.querySelector('#title')
  header.classList.add('reader')
  tools.setAttribute('role','group')
  tools.setAttribute('aria-label','阅读工具')
  const add=(parent,tag,cls='')=>{
    const el=document.createElement(tag)
    el.className=cls
    parent.append(el)
    return el
  }
  const pill=cls=>add(tools,'div','pill '+cls)
  const popup=add(header,'div','sheet')
  popup.hidden=true
  let opener
  function close(){
    opener?.setAttribute('aria-expanded','false')
    opener=null
    popup.hidden=true
    popup.replaceChildren()
  }
  function show(b,fill){
    const same=b===opener
    close()
    if(same)return
    opener=b
    b.setAttribute('aria-expanded','true')
    fill()
    popup.hidden=false
    popup.style.right=Math.max(8,Math.min(header.clientWidth-250,header.clientWidth-b.getBoundingClientRect().right))+'px'
  }
  function button(parent,label,key,fill){
    const b=add(parent,'button')
    b.title=label
    b.setAttribute('aria-label',label)
    b.innerHTML='<svg aria-hidden="true" viewBox="0 0 24 24">'+icons[key]+'</svg>'
    if(fill)b.onclick=()=>show(b,fill)
    return b
  }
  const action=(name,fn)=>{
    const b=add(popup,'button')
    b.textContent=name
    b.onclick=fn
  }
  const left=pill('solo')
  header.insertBefore(left,title)
  const toggle=button(left,'目录','view')
  toggle.id='toc'
  aside.id='outline'
  toggle.setAttribute('aria-controls',aside.id)
  const compact=matchMedia('(max-width:800px)')
  function outline(open){
    aside.hidden=!open
    aside.classList.toggle('open',open&&compact.matches)
    toggle.setAttribute('aria-expanded',String(open))
  }
  const reset=()=>{close();outline(false)}
  reset()
  toggle.onclick=()=>{close();outline(aside.hidden)}
  aside.onclick=()=>{if(compact.matches)outline(false)}
  const restricted=(parent,label,key)=>{
    const b=button(parent,label,key,()=>{
      add(popup,'b').textContent='只读快照'
      add(popup,'p').textContent=key==='review'?'此链接未开放批注和修订。':'此分享仅供阅读，请在原稿中'+label+'。'
    })
    b.title=label+' · 只读快照'
  }
  restricted(pill('solo edit'),'插入','add')
  const insert=pill('insert edit')
  restricted(insert,'插入表格','table')
  restricted(insert,'插入文本','text')
  restricted(insert,'插入图片','image')
  restricted(pill('solo review'),'审阅','review')
  const zoom=add(pill('zoom'),'select')
  zoom.setAttribute('aria-label','缩放')
  for(const n of [75,90,100,110,125,150,175,200])zoom.add(new Option(n+'%',n,false,n===100))
  zoom.onchange=()=>paper.style.setProperty('--scale',zoom.value/100)
  button(pill('solo'),'分享','share',()=>{
    action('复制链接',async e=>{
      const b=e.currentTarget
      try{await navigator.clipboard.writeText(url);b.textContent='已复制'}
      catch{window.prompt('请手动复制链接',url)}
    })
    action('打印…',()=>{close();window.print()})
  })
  const pair=pill('pair')
  button(pair,'阅读格式','format',()=>{
    add(popup,'b').textContent='阅读行距'
    for(const [name,value] of [['紧凑',1.55],['标准',1.95],['宽松',2.3]]){
      action(name,()=>{paper.style.lineHeight=value;close()})
    }
  })
  button(pair,'文稿信息','doc',()=>{
    add(popup,'b').textContent=title.textContent
    add(popup,'p').textContent=(tools.querySelector('.review.enabled')?'可批注快照':'只读快照')+' · MarkDocX'
    add(popup,'small').textContent='有效至 '+new Date(expires).toLocaleString('zh-CN',{hour12:false})
  })
  const dismiss=e=>{
    if(!popup.contains(e.target)&&!opener?.contains(e.target))close()
    if(compact.matches&&!aside.contains(e.target)&&!toggle.contains(e.target))outline(false)
  }
  const escape=e=>{
    if(e.key!=='Escape')return
    if(opener){opener.focus();close()}
    else if(!aside.hidden){outline(false);toggle.focus()}
  }
  document.addEventListener('pointerdown',dismiss)
  document.addEventListener('keydown',escape)
  compact.addEventListener('change',reset)
  window.addEventListener('resize',close)
  return ()=>{
    window.removeEventListener('resize',close)
    compact.removeEventListener('change',reset)
    document.removeEventListener('pointerdown',dismiss)
    document.removeEventListener('keydown',escape)
    left.remove()
    popup.remove()
    header.classList.remove('reader')
    tools.removeAttribute('role')
    tools.removeAttribute('aria-label')
  }
}

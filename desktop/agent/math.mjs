// Offline TeX -> self-contained paths. No loader, HTML, autoload or URLs.
import {mathjax} from 'mathjax-full/js/mathjax.js'
import {TeX} from 'mathjax-full/js/input/tex.js'
import {SVG} from 'mathjax-full/js/output/svg.js'
import {liteAdaptor} from 'mathjax-full/js/adaptors/liteAdaptor.js'
import {RegisterHTMLHandler} from 'mathjax-full/js/handlers/html.js'
import 'mathjax-full/js/input/tex/ams/AmsConfiguration.js'
const dom = liteAdaptor()
RegisterHTMLHandler(dom)
const document = mathjax.document('', {
  InputJax: new TeX({packages:['base','ams'],maxMacros:200,maxBuffer:4096}),
  OutputJax: new SVG({fontCache:'none'})
})
globalThis.mdxTypeset = (source,display,dark) => {
  if (!source || source.length>1200) return null
  try {
    document.inputJax[0].reset()
    const node = document.convert(source,{display})
    const svg = dom.firstChild(node)
    const [,y,w,h] = dom.getAttribute(svg,'viewBox').split(' ').map(Number)
    const em = display ? 18 : 15
    const width = Math.ceil(w*em/1000), height = Math.ceil(h*em/1000)
    if (!(width>0 && width<=4096 && height>0 && height<=600)) return null
    dom.setAttribute(svg,'width',String(width))
    dom.setAttribute(svg,'height',String(height))
    const xml=dom.outerHTML(svg).replaceAll('currentColor', dark?'#f0f0f4':'#222327')
    if (/merror|href=|url\(|<(?!\/?(?:svg|path|g|rect|text|line|polygon|polyline|circle|ellipse)\b)/i.test(xml)) return null
    return {xml,width,height,descent:Math.round((h+y)*em/1000)}
  } catch { return null }
}

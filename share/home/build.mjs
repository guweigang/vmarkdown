import { build } from 'esbuild'
import { execFileSync } from 'node:child_process'
import {
  readFileSync as read,
  writeFileSync,
  mkdirSync,
  readdirSync,
} from 'node:fs'
import { fileURLToPath } from 'node:url'
process.chdir(fileURLToPath(new URL('.', import.meta.url)))
const production = process.argv.includes('--production')
const out = production ? '../../site' : '../../dist/home-v2'
mkdirSync(out, { recursive: true })
const css = execFileSync(
  '../node_modules/.bin/tailwindcss',
  ['-i', 'home.css', '--minify'],
  { encoding: 'utf8' },
)
const png = (f) => 'data:image/png;base64,' + read(f).toString('base64')
const screenshot = (f) => production
  ? 'data:image/webp;base64,' + execFileSync('cwebp', ['-quiet','-lossless',f,'-o','-'],{maxBuffer:8*1024*1024}).toString('base64')
  : png(f)
const images = Object.fromEntries(
  readdirSync('images')
    .filter((x) => x.endsWith('.png'))
    .map((x) => [x.slice(0, -4), screenshot('images/' + x)]),
)
const js = (
  await build({
    absWorkingDir: process.cwd(),
    entryPoints: ['home.tsx'],
    bundle: true,
    minify: true,
    write: false,
    legalComments: 'inline',
    define: {
      REPORT: JSON.stringify(read('../purchase.md', 'utf8')),
      IMAGES: JSON.stringify({
        ...images,
        logo: png('../../assets/markdocx-128.png'),
      }),
    },
    banner: { js: '/*! ' + read('../web/ui/LICENSE.md', 'utf8') + ' */' },
  })
).outputFiles[0].text
writeFileSync(
  out + '/index.html',
  `<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title>MarkDocX · 从写作到审阅，一份文档。</title>
  <meta name="description" content="在 Mac 上用 Markdown 写作和排版，分享链接，在浏览器中阅读、批注和回复。">
  <link rel="canonical" href="https://markdocx.app/">
  <link rel="icon" href="../assets/markdocx-128.png">
  <link rel="apple-touch-icon" href="../assets/markdocx.png">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="MarkDocX">
  <meta property="og:title" content="MarkDocX · 从写作到审阅，一份文档。">
  <meta property="og:description" content="Write in Markdown, refine the layout on Mac and share a link for review.">
  <meta property="og:url" content="https://markdocx.app/">
  <meta property="og:image" content="https://markdocx.app/assets/markdocx.png">
  <style>` +
    css +
    '</style><body><div id="root"></div><script>' +
    js.replaceAll('</script', '<\\/script') +
    '</script></body></html>',
)

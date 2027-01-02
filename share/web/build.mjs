import { build } from 'esbuild'
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
await build({
  entryPoints: ['host-worker.mjs'],
  bundle: true,
  minify: true,
  target: 'es2020',
  format: 'esm',
  external: ['node:*'],
  outfile: 'host-v2.js',
})
const css = execFileSync(
  'node_modules/.bin/tailwindcss',
  ['-i', 'web/style.css', '--minify'],
  { encoding: 'utf8' },
)
await build({
  entryPoints: ['web/main.jsx'],
  target: 'es2020',
  format: 'iife',
  bundle: true,
  minify: true,
  loader: { '.png': 'dataurl', '.md':'text', '.css':'text' },
  outfile: 'client.js',
  legalComments: 'inline',
  banner: {
    js:
      '/*! ' +
      ['web/ui/LICENSE.md', 'node_modules/qrcode.react/LICENSE']
        .map((path) => readFileSync(path, 'utf8'))
        .join('\n') +
      ' */',
  },
})
const favicon = readFileSync('../assets/markdocx-128.png').toString('base64')
writeFileSync(
  'index.html',
  '<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="icon" type="image/png" sizes="128x128" href="data:image/png;base64,' +
    favicon +
    '"><title>MarkDocX · 在线分享</title><style>' +
    css +
    '</style></head><body><div id="app"><main class="gate"><div role="status" class="text-center">正在加载 MarkDocX…<p class="slow hint">若长时间没有响应，请刷新此页。</p></div></main></div><script src="/client.js" defer></script></body></html>',
)

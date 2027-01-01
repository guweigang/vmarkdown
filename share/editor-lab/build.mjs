import { build } from 'esbuild'
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
const css = execFileSync(
  '../node_modules/.bin/tailwindcss',
  ['-i', 'lab.css', '--minify'],
  { encoding: 'utf8' },
)
const icon = readFileSync('../../assets/markdocx-128.png').toString('base64')
const output = '../../dist/cloud-editor/'
import { mkdirSync } from 'node:fs'
mkdirSync(output, { recursive: true })
for (const [entry, out] of [
  ['worker.mjs', 'projection.js'],
  ['app.jsx', 'editor.js'],
]) {
  await build({
    entryPoints: [entry],
    outfile: output + out,
    format: entry === 'app.jsx' ? 'esm' : 'iife',
    bundle: true,
    minify: true,
    target: 'es2022',
    external: ['node:*'],
    define:
      entry === 'app.jsx'
        ? {
            WORKER_SOURCE: JSON.stringify(
              readFileSync(output + 'projection.js', 'utf8'),
            ),
          }
        : { 'import.meta.url': 'self.location.href' },
    loader: { '.md': 'text' },
    legalComments: 'inline',
  })
}
writeFileSync(
  output + 'index.html',
  `<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>包装耗材采购报告 · MarkDocX 在线编辑体验</title><link rel="icon" href="data:image/png;base64,${icon}"><style>${css}</style></head><body><div id="app"></div><script type="module" src="./editor.js"></script></body></html>`,
)

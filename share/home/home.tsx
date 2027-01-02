import React, { useState } from 'react'
import { createRoot } from 'react-dom/client'
import { Button } from '../web/ui/button'
import {
  Dialog,
  DialogContent,
  DialogTitle,
  DialogDescription,
  DialogClose,
} from '../web/ui/dialog'
import { Playground } from './playground'
import {
  ArrowRight,
  ArrowUpRight,
  Sun,
  Moon,
  Globe2,
  Menu,
  X,
  FileText,
  MessageSquareText,
  Sparkles,
  CodeXml,
  Maximize2,
  FileArchive,
  FileOutput,
  Signal,
  Wifi,
  BatteryFull,
  RotateCw,
  ChevronLeft,
  Ellipsis,
} from 'lucide-react'
declare const REPORT: string, IMAGES: Record<string, string>
const repo = 'https://github.com/guweigang/vmarkdown',
  share = 'https://share.markdocx.app/'
const version = '0.8.0'
const release = repo + '/releases/tag/v' + version
const assets = repo + '/releases/download/v' + version + '/'
const get = (key: string) => {
  try {
    return localStorage.getItem('home.' + key)
  } catch {}
}
const put = (key: string, v: string) => {
  try {
    localStorage.setItem('home.' + key, v)
  } catch {}
}
function Landscape() {
  return (
    <div className="sky" aria-hidden>
      <svg viewBox="0 0 1400 600" preserveAspectRatio="none">
        {Array.from({ length: 6 }, (_, i) => {
          let path = 'M0 600'
          for (let x = 0; x <= 1400; x += 2) {
            const k = x + 97 * i
            const y =
              104 +
              i * 66 +
              Math.min(x, 1400 - x) * 0.34 +
              26 * Math.sin(k / 63) +
              11 * Math.sin(k / 29) +
              4 * Math.sin(k / 8) +
              2 * Math.sin(k / 2.7) +
              Math.sin(k * 7) * 1.6
            path += 'L' + x + ' ' + y.toFixed(1)
          }
          return <path key={i} d={path + 'V600Z'} fill={'var(--r' + i + ')'} />
        })}
      </svg>
    </div>
  )
}
const english = `# Packaging supplies report
> Procurement · Quarterly replenishment
We plan to buy 10 cartons and 5 rolls of tape for ¥1,300 including tax. The first batch passed inspection. The second will arrive with a quality report.
## 1. Supplier quote
| Item | Qty | Unit (¥) | Total (¥) |
|---|---|---|---|
| Cartons | 10 | 120 | 1,200 |
| Tape | 5 | 20 | 100 |
| Total | | | 1,300 |
## 2. Acceptance
Check the quantity, material and labels on a sample from each batch. Packaging must resist moisture and pressure.
Warehouse and procurement staff sign off together and file this report with the original quote.
## 3. Payment terms
Payment is due within 30 days of acceptance and receipt of the invoice. Procurement must resolve any discrepancies and supply supporting records first.`
function App() {
  const [en, lang] = useState(() =>
    get('lang') ? get('lang') === 'en' : !navigator.language.startsWith('zh'),
  )
  const [dark, theme] = useState(() =>
    get('theme')
      ? get('theme') === 'dark'
      : matchMedia('(prefers-color-scheme:dark)').matches,
  )
  const [menu, setMenu] = useState(false),
    [tab, select] = useState(0),
    [modal, open] = useState(''),
    [playing, enter] = useState(location.hash === '#playground')
  React.useEffect(() => {
    const sync = () => {
      open('')
      enter(location.hash === '#playground')
    }
    window.addEventListener('hashchange', sync)
    return () => window.removeEventListener('hashchange', sync)
  }, [])
  const play = () => {
    location.hash = 'playground'
  }
  const t = (a: string, b: string) => (en ? b : a)
  const mode = dark ? 'dark' : 'light',
    pic = (name: string) => IMAGES[name + '-' + mode]
  React.useLayoutEffect(() => {
    document.documentElement.lang = en ? 'en' : 'zh-CN'
    document.documentElement.classList.toggle('dark', dark)
    document.title =
      'MarkDocX · ' + t('写作、排版与审阅', 'Writing, layout & review')
  }, [en, dark])
  const items = [
    [
      FileText,
      t('写作排版', 'Writing'),
      t('让 Markdown 拥有纸张的版式。', 'Give Markdown a page of its own.'),
      t(
        '在连续视图里专注写作，切到分页视图调整纸张、页边距和标题样式。',
        'Write in a continuous view. Switch to pages to refine margins, paper size and heading styles.',
      ),
      'doc',
    ],
    [
      MessageSquareText,
      t('在线审阅', 'Review'),
      t('把讨论留在原文旁。', 'Keep feedback in context.'),
      t(
        '分享一个链接，审阅人用浏览器就能核对报价、回复批注。回到 Mac，继续处理同一条讨论。',
        'Share a link so reviewers can check a quote and reply in a browser. Continue the discussion on your Mac.',
      ),
      'desktop',
    ],
    [
      Sparkles,
      t('AI 助手', 'AI assistant'),
      t('让 AI 帮你核对细节。', 'Get a second look with AI.'),
      t(
        '核查表格金额与合同条款，跳回原文查看依据。由你决定是否采纳每一处建议。',
        'Check totals and contract terms against the source. You decide which changes to accept.',
      ),
      'chat',
    ],
    [
      CodeXml,
      t('自动化', 'Automation'),
      t('常用步骤，录一次就够。', 'Record once. Reuse often.'),
      t(
        '录制宏，复用日常排版步骤。也可以在 Plugin Studio 编写脚本和自定义表格函数。',
        'Record formatting steps as a macro, or build scripts and custom table functions in Plugin Studio.',
      ),
      'studio',
    ],
  ] as const
  const nav = [
    ['tour', t('产品功能', 'Features')],
    ['formats', t('文档格式', 'Formats')],
  ]
  const demo = t('体验在线文档', 'Try a document'),
    download = t('下载 Mac 版', 'Download for Mac')
  const showDownloads = (e: React.MouseEvent<HTMLAnchorElement>) => {
    if (e.metaKey || e.ctrlKey || e.altKey || e.shiftKey) return
    e.preventDefault()
    setMenu(false)
    open('download')
  }
  const actions = (
    <div className="actions">
      <Button onClick={play}>
        {demo}
        <ArrowRight />
      </Button>
      <Button variant="outline" asChild>
        <a
          href={release}
          onClick={showDownloads}
          target="_blank"
          rel="noreferrer"
        >
          {download}
          <ArrowUpRight />
        </a>
      </Button>
    </div>
  )
  const zoom = (name: string, label: string) => (
    <button
      className={'shot ' + name}
      aria-label={t('放大', 'Enlarge ') + label}
      onClick={() => open(name)}
    >
      {name === 'phone' ? (
        <>
          <span className="display-area">
            <span className="device-status" aria-hidden="true">
              9:41{' '}
              <span>
                <Signal />
                <Wifi />
                <BatteryFull />
              </span>
            </span>
            <img src={pic(name)} alt={label} />
            <span className="device-browser" aria-hidden="true">
              <ChevronLeft />
              <span>
                share.markdocx.app
                <RotateCw />
              </span>
              <Ellipsis />
            </span>
          </span>
          <span className="bezel" aria-hidden="true">
            <i />
            <i />
            <i />
            <i />
          </span>
        </>
      ) : (
        <img src={pic(name)} alt={label} />
      )}
      <Maximize2 />
    </button>
  )
  if (playing)
    return (
      <Playground
        report={en ? english : REPORT}
        t={t}
        logo={IMAGES.logo}
        dark={dark}
        onTheme={() => {
          theme(!dark)
          put('theme', dark ? 'light' : 'dark')
        }}
        onExit={() => {
          history.replaceState(null, '', location.pathname + location.search)
          enter(false)
        }}
      />
    )
  return (
    <>
      <header
        onKeyDown={(e) => {
          if (e.key === 'Escape') setMenu(false)
        }}
      >
        <div className="bar">
          <a className="brand" href="#top" onClick={() => setMenu(false)}>
            <img src={IMAGES.logo} alt="" />
            MarkDocX
          </a>
          <nav className={menu ? 'open' : ''}>
            {nav.map(([id, label]) => (
              <a key={id} href={'#' + id} onClick={() => setMenu(false)}>
                {label}
              </a>
            ))}
            <a href={repo} target="_blank" rel="noopener noreferrer">
              GitHub ↗
            </a>
            <a href={share}>{t('登录', 'Sign in')} ↗</a>
          </nav>
          <div className="tools">
            <Button
              variant="ghost"
              onClick={() => {
                put('lang', en ? 'zh' : 'en')
                lang(!en)
              }}
            >
              <Globe2 />
              {t('EN', '中文')}
            </Button>
            <Button
              variant="ghost"
              size="icon"
              aria-label={dark ? t('浅色', 'Light') : t('深色', 'Dark')}
              onClick={() => {
                put('theme', dark ? 'light' : 'dark')
                theme(!dark)
              }}
            >
              {dark ? <Sun /> : <Moon />}
            </Button>
            <a href={share}>{t('登录', 'Sign in')}</a>
            <Button asChild>
              <a href={release} onClick={showDownloads}>
                {t('下载', 'Download')}
              </a>
            </Button>
            <Button
              className="hamb"
              variant="ghost"
              size="icon"
              aria-label={t('菜单', 'Menu')}
              aria-expanded={menu}
              onClick={() => setMenu(!menu)}
            >
              {menu ? <X /> : <Menu />}
            </Button>
          </div>
        </div>
      </header>
      <main id="top">
        <section className="hero">
          <h1>
            {t('从写作到审阅，', 'Write and review, ')}
            <span>{t('一份文档。', 'together.')}</span>
          </h1>
          <p>
            {t(
              '用 Markdown 写作，在 Mac 上精细排版。',
              'Write in Markdown. Refine the layout on Mac.',
            )}
            <br className="sm:hidden" />
            {t(
              '分享一个链接，随处阅读和批注。',
              ' Share a link to read and comment anywhere.',
            )}
          </p>
          {actions}
          <div className="stage">
            <Landscape />
            {zoom('doc', t('Mac 采购评估报告', 'Mac procurement report'))}
            {zoom('phone', t('手机审阅', 'Mobile review'))}
          </div>
        </section>
        <section id="tour">
          <h2>
            {t('一份报告，四种工作方式。', 'One report. Four ways to work.')}
          </h2>
          <div className="tabs">
            {items.map(([Icon, label], i) => (
              <Button
                variant="ghost"
                key={i}
                aria-pressed={i === tab}
                onClick={() => select(i)}
              >
                <Icon />
                {label}
              </Button>
            ))}
          </div>
          <div className="showcase">
            <div>
              <h3>{items[tab][2]}</h3>
              <p>{items[tab][3]}</p>
              <Button variant="link" onClick={play}>
                {demo}
                <ArrowRight />
              </Button>
            </div>
            {zoom(items[tab][4], items[tab][1])}
          </div>
        </section>
        <section id="formats">
          <h2>
            {t('文件在手，格式由你选。', 'Your files. Your choice of format.')}
          </h2>
          <div className="formats">
            {[
              [
                FileText,
                'Markdown',
                t(
                  '保留纯文本 .md，随时用喜欢的编辑器打开。',
                  'Keep plain .md files that open in your favorite editor.',
                ),
              ],
              [
                FileArchive,
                'MarkDocX',
                t(
                  '用 .mdocx 将正文、图片、排版、批注和宏打包带走。',
                  'Bundle text, images, layouts, comments and macros in a single .mdocx file.',
                ),
              ],
              [
                FileOutput,
                'Word & PDF',
                t(
                  '用 DOCX 交换审阅稿，或导出 PDF 交付定稿。',
                  'Exchange drafts in DOCX or distribute a finished PDF.',
                ),
              ],
            ].map(([Icon, label, desc]: any) => (
              <div key={label}>
                <Icon />
                <h3>{label}</h3>
                <p>{desc}</p>
              </div>
            ))}
          </div>
        </section>
        <footer id="dev">
          <h2>{t('从第一段开始。', 'Start with a paragraph.')}</h2>
          {actions}
          <div>
            <a
              href="https://www.bullsoft.org/"
              target="_blank"
              rel="noopener noreferrer"
            >
              © {t('布尔软件', 'Bullsoft')}
            </a>
            <a href={share}>{t('分享管理', 'Manage shares')} ↗</a>
          </div>
        </footer>
      </main>
      <Dialog open={!!modal} onOpenChange={(v) => !v && open('')}>
        <DialogContent
          showCloseButton={false}
          className={modal === 'download' ? 'downloads' : 'lightbox'}
        >
          <DialogClose className="dismiss" aria-label={t('关闭', 'Close')}>
            <X />
          </DialogClose>
          {modal === 'download' ? (
            <>
              <DialogTitle>MarkDocX {version}</DialogTitle>
              <p>
                {t(
                  '用模板从 Excel、CSV 或 JSON 生成文稿。保留本机连接，下次刷新时先核对差异，再更新正文、表格和图表。',
                  'Generate documents from Excel, CSV or JSON with reusable templates. Keep a local connection to preview changes before updating text, tables and charts.',
                )}
              </p>
              <DialogDescription>
                {t(
                  '适用于 macOS 15 或更高版本。请在「关于本机」中查看芯片类型。',
                  'Requires macOS 15 or later. Check your chip in About This Mac.',
                )}
              </DialogDescription>
              <Button asChild>
                <a
                  href={
                    assets + 'MarkDocX-' + version + '-macos-arm64-adhoc.dmg'
                  }
                >
                  Apple Silicon · DMG
                </a>
              </Button>
              <Button asChild variant="outline">
                <a href={assets + 'MarkDocX-macos-x64.zip'}>Intel Mac · ZIP</a>
              </Button>
              <p>
                {t(
                  '本版使用 ad hoc 签名，未经 Apple 公证。安装前请备份文稿。',
                  'Ad hoc signed, without Apple notarization. Back up your documents before installing.',
                )}
              </p>
              <div className="release-links">
                <a href={release}>
                  {t('发布说明与其他下载', 'Notes and all downloads')}
                </a>
                <a href={assets + 'SHA256SUMS'}>DMG SHA256</a>
              </div>
            </>
          ) : (
            <>
              <DialogTitle className="sr-only">MarkDocX</DialogTitle>
              <DialogDescription className="sr-only">
                {t('产品截图', 'Product screenshot')}
              </DialogDescription>
              {modal && <img src={pic(modal)} alt="MarkDocX" />}
            </>
          )}
        </DialogContent>
      </Dialog>
    </>
  )
}
createRoot(document.getElementById('root')!).render(<App />)

# MarkDocX 在线分享与独立账号

[设计与边界](../desktop/SHARE_ACCOUNTS.md) · [账号中心](https://share.markdocx.app/)

## 在线审阅

[在线批注](REVIEW-P1.md) · [双向同步](REVIEW-P2.md)。创建或修改权限时勾选「允许登录用户批注」。网页中选中单段或单个单元格内的文字，点「添加批注」。登录后点黄色高亮或讨论摘录可双向定位。选区最多 500 个 UTF-16 单元，单条发言最多 1500 个，每链接最多 300 条。登录用户可读全部历史讨论，向新群体分享时建议另建链接。

在创建分享的 Mac 打开同路径的已保存原稿。当前可编辑标签约每 15 秒检查一次，正在输入或有草稿时推迟导入。也可使用「管理在线分享 → 同步到审阅窗格」。旧版链接需先打开分享时的版本手动同步一次。网页创建的分享和未命名稿没有原稿绑定。

在审阅窗格对在线批注点「回复 → 发布」「解决」或「重开」，确认后发给所有审阅人。普通本地批注不上传。正文仍是快照，关闭批注、撤销或过期不会清除已存讨论，但不能再发布。原稿改动后按段落、表格行列和摘录上下文定位。无法确认时跳过新批注，已有讨论保留并标记未定位。

## 使用

- Mac 用「文件 → 分享与审阅 → 分享当前文稿」或顶部分享菜单。预览冻结点击时正文，不保存本地草稿。取消只需关闭分享窗口。检查快照、图片提示和有效期后创建链接。管理入口也可单独打开。
- 新用户在浏览器用系统通行密钥创建 MarkDocX 账号。Mac 首次选择「在浏览器登录」，核对配对码与账号后只确认自己发起的请求。不会使用或关联 VMan 账号。网页会话 8 小时，Mac 登录 30 天。退出只撤销本次会话。可在登录后添加备用通行密钥，目前没有邮箱找回。
- 旧版 Mac 的本机 Share.owner 可自动换取原管理员会话，无须选文件。若要在网页直接管理该账号，首次在官网迁移旧版管理账号并添加通行密钥。单独创建的新账号不会继承管理员链接。不要向收件人提供 Share.owner 或 Share.device。
- 默认 7 天、只读、独立访问码，可选 1 或 30 天。访问码和公开链接可被转发。权限修改后有效期重算、旧码失效。撤销后拒绝新请求，阅读页约每 20 秒及回到前台时复核，不能收回已复制的内容。撤销不立即删除 U3 对象。
- 预览为简化阅读排版。标题、文字、管道表、代码和部分文内图片可用，需人工核对敏感内容。包内图片可解码后重新编码。外部图片不下载。单个快照 700 KB，每账号试用期累计 100 条记录。

## 部署与验收

1. 在 share 目录运行 npm ci 和 sh build.sh，使用当前 V3 和 Emscripten。生成的 generated/altare.mjs 放到 website 的 apps/share/altare.mjs，与 component.toml、app.json、index.html、client.js、host-v2.js 一起发布。保留 data、u3.json 和 legacy.sha256。将 site/site.mts 同步到 apps/markdocx/site.mts，保留官网静态文件。不要将私有配置打入静态包。
2. 生产数据库为 Altare PostgreSQL markdocx 的 mdx_live。VHTTPD 挂载 migration/resource.toml 中的 mdxpg 资源，启动环境通过 PGPASSFILE、PGSSLROOTCERT 和 PGSSLMODE=verify-full 配置独立服务账号，连接池上限 3。分享域名使用 DNS only CNAME 指向 edge.go.altare.global，Altare HTTPS 回源到现有 website 的 27569 端口。分享路径应在官网通配路由之前加载。历史 D1 代码和配置只用于迁移核验。写入 PostgreSQL 后禁止直接切回旧库。见[迁移记录](ALTARE-MIGRATION.md)。
3. WebAuthn 要求用户验证。默认设备授权有效 180 秒，只能被发起端领取一次。浏览器仅用安全 HttpOnly Cookie，原生通过 NSURLSession 独立提交请求，设备令牌仅保存在本机权限 0600 的应用支持文件中。WebKit 仅打开随包资源。线上分享页不会接收原始文件和设备令牌。
4. 使用 node review-qa.mjs 验证桌面及手机视口的双人审阅、权限与撤销。使用 node account-qa.mjs 做虚拟通行密钥、跨账号及设备授权验证，node qa.mjs --mobile-author 测试原管理员与移动视口。可通过 CHROME 指定浏览器路径。测试会创建真实测试账号和示例数据。python3 check.py https://share.markdocx.app 用原账号回归链接接口。desktop/build-macos.sh 同时打包本机阅读器。

## Web 组件与构建

- Web 入口是 web/main.jsx，阅读和管理页分别在 web/reader.jsx 与 web/manage.jsx。web/ui 的组件来自 [shadcn/ui 官方注册表](https://ui.shadcn.com/r/styles/new-york-v4/button.json) 的 new-york-v4 系列，保留 MIT 许可。本地调整包含 cn 导入、中文关闭按钮，以及为选区控制器导出文本框样式。
- 使用 npm ci 后执行 node web/build.mjs，Tailwind CSS 和图标会在本地编译并写入 index.html、client.js。两份产物一起发布，运行时不请求组件 CDN。切勿直接编辑生成的 index.html。
- Mac 内嵌页由 desktop/stage-share.sh 使用 native.html、web/native.jsx 和 browser.js 构建。Mac 和 Web 复用 shadcn/ui、Paper 和 CopyButton。Mac 的剪贴板、账号和分享请求由 WKWebView 桥接到宿主。两端共用 VMarkdown 阅读投影，Web 由 parse.js 加载专用 Worker。Web 正文使用稳定的 DOM 文本节点，discussion-ui.js 管理 Range、重叠选区、滚动和轮询，控件使用 shadcn 的 buttonVariants、badgeVariants 和文本框样式。
- 预览回归可运行 PREVIEW=1 node account-qa.mjs、PREVIEW=1 node review-qa.mjs 和 node toolbar-qa.mjs <分享链接> --preview。预览仅替换页面文件，账号和分享接口仍访问线上服务，请只使用示例文稿。测试截图写入 dist/web-review。
- 安装 Playwright 对应的 Chromium 和 WebKit 后运行 node keyboard-qa.mjs。脚本读取采购报告，在本地模拟接口，分别缩短视觉视口和整个窗口，检查引用、输入框与发送按钮的位置。截图只包含键盘上方的可见区域。系统选词手柄、输入法候选栏和键盘动画仍需在真机验证。

# 在线分享 P2 与 Altare PostgreSQL 迁移方案

## 最终部署

生产已删除 markdocx-share Worker。以下迁移步骤仅供追溯，禁止重跑冻结和切库脚本。D1 仅作历史归档。旧代理入口 /_share 及其子路径一律拒绝。浏览器内的 Web Worker 继续执行本地 WASM。

share.markdocx.app 使用 DNS only CNAME 指向 edge.go.altare.global。Altare 将 HTTPS 送到 website 实例的现有 27569 端口。边缘转发后的 Host 可能变化，入口根据域名或转发域名跳转到 /read，Location 不含片段，浏览器保留旧链接的 # 标识。/read、/api、/client.js 和 /host-v2.js 由 docshare.direct 按路径分发。不要将转发域名作为授权依据。原生设备令牌和浏览器会话仍由账号层校验。

发布前后从公网测试旧链接、账号列表、两端创建分享、批注回复与同步，比较三个站点首页状态及摘要。只测本机 Host 或只检查配置应用成功不足以放行。发生故障时保留 CNAME，恢复上一版可用的 VHTTPD 路由和处理器，数据库继续使用 PostgreSQL。

## 历史迁移范围和约束

保留 share.markdocx.app 和 WebAuthn RP ID，复用 website 的 VHTTPD + VJSX。账号、设备、权限判断、批注与讨论由分享应用处理。Cloudflare 在过渡期可以转发 HTTP，最终只保留域名、代理和 HTTPS。U3 对象、现有访问码及撤销元数据不动。浏览器使用 P2 同源解析。其他应用配置、域名和进程不变。

## 顺序与放行条件

1. 记录 Cloudflare 版本、D1 结构、原链接正文摘要和三个监听器响应。备份分享应用。核实部署版本的 PostgreSQL 驱动、证书验证、WebAuthn、响应头及单应用加载能力。先在隔离路径验证，不能为分享强制重启整个实例。
2. 从 D1 一致性快照拷贝 accounts、passkeys、sessions、challenges、devices、links、discussion_access、discussion_messages、discussion_state。保留 NULL、秒级时间、计数器、UTF-8、父子关系、锚点和消息 rowid 顺序。D1 内部表排除。按外键顺序导入独立 PostgreSQL schema，事务内逐表按主键排列比对每一列及记录数，有差异立即回滚。通过 TLS verify-full 连接，凭据与导出只进受保护的临时目录或管道。运行时最小权限。
3. 灰度验证旧账号、Mac Bearer、Cookie、注册和通行密钥登录、访问码、跨账号拒绝、原链接及快照读取。先部署兼容入口，切换前短暂冻结写入并排空在途请求，再做最终一致性复制，保持旧链接只读可用。唯一写入端确认后才放开写入。切流后验证无新 D1 写入。
4. 用合成采购报告对比 Mac 和浏览器，核对表格、转义、图片、代码、选区、回复、解决、重开、重复同步和撤销。撤销测试链接。对比其他站点的状态、响应摘要及 PID。
5. 未开始 PG 写入前可直接切回原版本。已发生写入时先冻结变更，核对并反向合并新增和删除的行、修订号及会话失效，再切回；不得用旧快照覆盖新数据。保留旧 D1 供核验，不删除源库。未完成验证的阶段保持原服务。

## 生产切换记录 · 2026-12-30

生产路径为 share.markdocx.app → Cloudflare 转发与静态脚本 → markdocx.app/_share → 原 website 实例的 docshare → Altare PostgreSQL 的 markdocx / mdx_live。私有 U3 桶和 VHTTPD 访问权限元数据沿用。Cloudflare 当前版本 a5f6d43e-61a0-4ddf-8a92-b52fcde525b0 不绑定 D1，仍保留一个 Worker 做 HTTPS 转发、回源鉴别、CSP 和静态脚本分发。账号、WebAuthn 和审阅操作在 VJSX 执行。不要单独删除自定义域名对应的 Worker。

预演显示仅 docshare.http 变更，但 VHTTPD 0.9.8 拒绝热加载，返回 engine_drain_required。经授权在维护窗口调用现有守护机制重启一次。第 17 秒三个监听器均返回原状态和原响应摘要，状态依次为 200、200、307。官网外部 HTML 逐字节相同。过渡期间公网静态资源 404 导致只读网关误判后端版本，旧报告检查一度为 403，Mac 列表一度为 503。切换到直接转发并把同一份静态解析脚本放到代理后恢复。历史 freeze.js 依赖不可用的公网路径，不能照搬到下一次切换。

### 最终数据基线

| 表 | 记录数 |
| --- | ---: |
| accounts | 39 |
| passkeys | 38 |
| sessions | 6 |
| challenges | 0 |
| devices | 0 |
| links | 25 |
| discussion_access | 14 |
| discussion_messages | 44 |
| discussion_state | 7 |

共 173 条。D1 导出通过 SQLite 外键检查，PostgreSQL 事务内逐表双向 EXCEPT ALL 和计数一致。初次快照到只读窗口间原服务清理了 37 条已过期会话，无有效会话丢失。D1 冻结时、切流后、线上回归后导出相同，SHA-256 为 864c87ac63f42bfa50b3910a25ea399f5821edc83611e966bb5654697a485b34。原库保留，临时数据库和本机导出已清理。新账号测试后 mdx_live 含 41 个账号、27 条分享和 48 条讨论记录。服务端连接使用 mdx_share、TLS 1.3、verify-full，凭据在主机私有配置中。

### 验收与运维

- 旧 Mac 会话无须重新登录。旧采购报告读取 200，10 块正文摘要不变。切换前 3 条讨论和 1 条回复切换后仍可拉取。未逐一使用存量用户的实体通行密钥。
- 两个隔离浏览器账号在生产完成通行密钥注册、退出重登、桌面与手机视口批注、回复和权限拒绝。使用合成文稿，Mac 原生分享控制器及体验包自动同步，Web 实际上传。两端 12 块内容与图序一致，两张图均为 128 × 128。Mac 原稿 UTF-8 偏移 117、135、3073 分别命中 200、示例、30 日。再次同步无重复，原稿字节未变。两轮测试链接均已撤销。隔离库另验证了重复发帖、解决和重开。
- 默认 wrangler.toml 使用 proxy.js。legacy-d1.toml、freeze.toml 和 migration/switch.sh 仅为本次留档。switch.sh 的回退分支仅适用于放开写入之前。以后维护必须从 mdx_live 备份开始，不能把本次快照重新导入线上。

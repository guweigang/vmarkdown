# MarkDocX 产品定位与 1.0 路线

**AI 原生、可编程、本地优先的专业文档工作台。** 人与 Agent 共同制作专业文稿。作者保留可携带、可继续编辑的原件，决定采纳哪些修改、何时发布、向谁分享。

优先服务用 Markdown 与 Agent 写技术文档的开发者、技术作者，以及需要反复核对数据和交付版本的采购、研究与咨询人员。企业私有化需求先做访谈。用两个任务判断投入是否有效。

- 从代码仓库的 Markdown 初稿开始，核对所有章节、代码示例与图片，审阅 AI 改写，保留可追踪的源码。
- 从报价数据生成采购报告，复核合计和合同条款，发链接征求意见，逐项处理后交付可编辑的 MDocX 或 PDF。需要 Office 时才转换。

## 版本目标

| 版本 | 投入 | 进入下一阶段前的验证 |
| --- | --- | --- |
| 0.6.1 | 稳定性、操作一致性、VMan Auth 小范围接入 | 旧版升级和本地读写无登录依赖，账号关联不串号，旧链接、署名和批注可用，能关闭新入口 |
| 0.7.0 | [文档 Agent 和 VJSX 语法扩展](desktop/PLAN_070.md)，统一工具、执行证据和渲染 | 长文档全量查询不漏项，计算可复核，中断恢复不重复改稿，写入逐项确认且可撤销 |
| 0.8.0 | [A 阶段文稿数据](desktop/PLAN_080.md)、可编程文稿、模板、授权数据源和自动化 | 同一模板更换数据后可重建报告，缺失输入有提示，宏与外部 Agent 遵守同一权限。评估 CLI、SDK 和 MCP |
| 0.9.0 | 专业排版、交付、分享与回传审阅 | 多页报告跨设备重开，图片与题注完整，PDF 与分页一致，Word 往返损失可预见，回传冲突不静默覆盖 |
| 1.0 | 产品成熟度和商业验证 | 完成升级、崩溃恢复、性能及兼容性验收，Developer ID 签名和公证，验证付费意愿与支持成本 |

从 0.6.1 开始邀请 10–20 位目标用户携带自己的文稿试用。记录独立完成率、耗时、漏项与返工、两周后是否再次使用和愿意付费的环节。未验证的需求不直接排入版本。数据丢失、越权或误覆盖阻断发布。

在线编辑保留隔离原型，暂停开发与上线。继续维护线上阅读、批注、同步和权限。实时共编、组织管理、团队知识库、完整 Web Office 暂不投入。只有反复观察到审阅无法完成实际交付、且用户愿意使用在线编辑时再评估。

详见[目标架构](ARCHITECTURE.md)与 [0.6.1 验收计划](desktop/PLAN_061.md)。以下保留引擎与桌面历史规划，排期以上表为准。

## 既有工程路线

See [the target architecture and acceptance criteria](ARCHITECTURE.md). P0 brings desktop Markdown parsing and rendering behind the V host. P1 uses that host for native online sharing. P2 shares the V reading projection with browser uploads through a local WebAssembly worker. See [validation and rollout limits](share/PORTABLE-HOST.md).

## VMarkdown engine scope

[MarkDocX](https://markdocx.app) is built on `vmarkdown`, a typed, source-aware Markdown engine for V. Its primary job is to
turn Markdown into a trustworthy AST that applications can inspect, transform,
lint, render, and persist.

The core product surface is:

- Markdown parsing and explicit dialects
- typed block and inline AST nodes with source spans
- validation, traversal, queries, rewrites, and linting
- text, Markdown, JSON, HTML, and terminal rendering
- stable identities and the versioned VMDA persistence format

The CLI, interactive preview/editor, file-encoding adapters, Mermaid renderer,
generic diagram schema, and ingest store are application or integration layers.
They remain supported, but they should not drive new core APIs merely to make
the public surface symmetrical.

## Scope rules

- Freeze the `0.1` public surface except for demonstrated correctness,
  portability, or usability problems.
- Require a real caller or reference integration before adding a new public API.
- Do not add `_checked`, `_with_options`, or `_with_limits` variants solely for
  naming symmetry. Prefer one cohesive operation when a new use case genuinely
  needs several controls.
- Keep the default path simple. Advanced validation and resource controls are
  boundary tools, not the primary quick-start experience.
- Put new preview, diagram, storage, or CLI behavior behind an application-layer
  boundary so the core engine can stay understandable and embeddable.

## Milestones

### 0.1 — Contract and release baseline

- Publish the accumulated parser, AST, conformance, safety, and persistence work.
- Document user-visible changes, compatibility guarantees, and the VMDA format.
- Ship tested macOS and Windows artifacts with project and third-party
  licenses.
- Treat the public API contract and conformance suites as release gates.

### 0.2 — Package boundaries

- Inventory public declarations by core, integration, and application layer.
- Move preview/editor and diagram functionality behind explicit V submodules or
  companion packages without changing their behavior first.
- Reduce the core README to installation, parsing, transformation, rendering,
  and persistence; move application manuals into focused documents.
- Add reference integrations for a renderer, a lint/fix workflow, and an
  incremental-ingest consumer before designing more APIs.

### 0.3 — Source-aware transformations

- Improve edit generation around source spans so transformations can preserve
  untouched source text and formatting.
- Define conflict handling and composition for multiple structural edits.
- Measure reparsing and transformation performance on real Markdown corpora.

## Desktop backlog

Desktop releases target macOS. Windows desktop releases are paused.

Desktop integrations run their JavaScript and TypeScript in vjsx. The app
neither bundles Node.js nor requires it on the user's machine.

- [ ] Use [QMD](https://github.com/tobi/qmd) as a reference for optional local
  semantic search. Evaluate native embedding and vector storage backends
  callable from V or vjsx. Benchmark embedding-only retrieval on Chinese and
  mixed-language documents for result quality, total disk use, and reliable
  navigation to Markdown source spans. Keep ripgrep as the default for exact
  matches and unsaved edits.
- [x] Import HTML pages into an editable macOS Desktop tab using
  [Defuddle](https://github.com/kepano/defuddle), LinkeDOM, and vjsx.
- [x] Run locally installed JavaScript commands against the current document
  with AST heading access and a single-step undo.

## Continuous engineering work

- Fuzz the V callback bridge and VMDA decoder, not only the vendored md4c core.
- Run sanitizer builds for the C boundary where CI environments support them.
- Track the vendored md4c revision and review upstream changes deliberately.
- Maintain cross-platform tests and benchmark trends without turning noisy CI
  timing into a strict microbenchmark.

## Non-goals for 0.1

- Source-exact Markdown round trips
- Complete Mermaid compatibility
- A general-purpose diagram interchange standard
- A full-screen editor competing with dedicated editors
- More public API variants without a concrete consumer
